// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// Settings' Spot Sources page: see SpotSourcesPage.h. Its parts: its search table; a DX cluster node's form (ADIFNodeForm); the
// page's group; the cards, made again only where what they show changed, and their order; each card's state and pills; saving and
// removing; Add Spot Source, a sheet; and the group's heading and search.
#import "Settings/Pages/SpotSourcesPage.h"
#import "Settings/Pages/AccountsPage.h"
#import "Settings/SettingsInternal.h"
#import "Settings/StatusSnapshot.h"
#import "Settings/SettingsWindowInternal.h"

#import "UI/Theme.h"
#import "UI/Cards.h"
#import "UI/Controls.h"
#import "UI/Presenting.h"
#import "Foundation/Observe.h"
#import "Foundation/Signposts.h"
#import "Foundation/L10n.h"

#import "Services/Lookup.h"
#import "Services/Spots.h"

#include "Foundation/PluginHost.h"
#include "adif_spec.h"

#include <algorithm>
#import "Foundation/Strings.h"

using namespace settingsinternal;

namespace {

// PSKReporter's Reports and ClubsOTA's Spots: their items, in order (English, N()).
NSArray<NSString *> *pskQueries() { return @[ N(@"My callsign"), N(@"Around my grid square"), N(@"My ARRL section's region"), N(@"My state") ]; }
NSArray<NSString *> *clubsotaBoards() { return @[ N(@"Its own spots and the RBN's"), N(@"Its whole board, with POTA's") ]; }

// What the page shows, in its order: each group's heading, then what is in it (Search.h, searchEntries); the page labels its rows
// from it, so each label is written once.
const settingssearch::Entries &entries() {
    static const settingssearch::Entries table = {
        {@"settings.spots", nil, N(@"Configured Sources")},
        {@"settings.spots", @"settings.spots.add", N(@"Add…")},
        // Each card: its name, which is its switch's (a row named as the card: search finds the switch by it, and shows it with the
        // card opened), the line under it, then what it holds.
        {@"settings.spots", @"settings.spots.spothole", @"Spothole", nil, &settings::spotsSpothole.spec, false},
        {@"settings.spots", @"settings.spots.card.spothole", N(@"POTA, WWFF, GMA and other programs, and DX clusters")},
        {@"settings.spots", @"settings.spots.spotholeprograms",
         @"Programs' spots: POTA, WWFF, GMA, WWBOTA, IOTA and the others it gathers (never SOTA)", nil, &settings::spotsSpotholePrograms.spec},
        {@"settings.spots", @"settings.spots.spotholedx", @"Plain DX spots: the DX clusters it reads", nil, &settings::spotsSpotholeDx.spec},
        {@"settings.spots", @"settings.spots.psk", @"PSKReporter", nil, &settings::spotsPsk.spec, false},
        {@"settings.spots", @"settings.spots.card.psk", N(@"Who hears whom, on the digital modes")},
        {@"settings.spots", @"settings.spots.pskquery", N(@"Reports"), nil, &settings::spotsPskQuery.spec, true, nil,
         ^NSString * { return T(pskQueries()[(NSUInteger)std::clamp(spotfeeds::config().pskQuery, 0, 3)]); }},
        {@"settings.spots", @"settings.spots.pskcall", N(@"Callsign"), nil, &settings::spotsPskCall.spec, true, N(@"your callsign (Your Station)")},
        {@"settings.spots", @"settings.spots.pskarea", N(@"State or section"), nil, &settings::spotsPskArea.spec, true, N(@"from your grid square")},
        {@"settings.spots", @"settings.spots.email", N(@"Your email"), nil, &settings::spotsPskEmail.spec, true, N(@"optional")},
        {@"settings.spots", @"settings.spots.save", N(@"Save")},
        {@"settings.spots", @"settings.spots.clubsota", @"ClubsOTA", nil, &settings::spotsClubsota.spec, false},
        {@"settings.spots", @"settings.spots.card.clubsota", N(@"Park activations, from an independent club programme")},
        {@"settings.spots", @"settings.spots.clubsotawhich", N(@"Spots"), nil, &settings::spotsClubsotaBoard.spec, true, nil,
         ^NSString * { return T(clubsotaBoards()[spotfeeds::config().clubsotaBoard ? 1 : 0]); }},
        {@"settings.spots", @"settings.spots.account.clubsota", N(@"Account…")},
        {@"settings.spots", @"settings.spots.clubsota.remove", N(@"Remove")},
        {@"settings.spots", @"settings.spots.hrdlog", @"HRDLog.net On Air", nil, &settings::spotsHrdlog.spec, false},
        {@"settings.spots", @"settings.spots.card.hrdlog", N(@"Your frequency, mode and rig, as you log")},
        {@"settings.spots", @"settings.spots.account.hrdlog", N(@"Account…")},
    };
    return table;
}
NSString *label(NSString *group, NSString *control) { return settingssearch::label(entries(), group, control); }
NSString *groupTitle(NSString *group) { return settingssearch::title(entries(), group, nil); }  // English: sectionGroup translates

}  // namespace

#pragma mark - The form of a DX cluster node

// A DX cluster node's settings, in each node's card and in Add Spot Source: its name, its host and port (a list of known nodes, or
// typed), the login, the commands sent after logging in (with ones its software documents to insert), and whether to leave out
// skimmer spots. Identifiers: <prefix>.nodename, .node, .login, .commands, .insert, .noskimmer.
@interface ADIFNodeForm : NSObject <NSComboBoxDelegate>
- (instancetype)initWithPrefix:(NSString *)prefix;
@property(nonatomic, readonly) NSView *view;
@property(nonatomic, readonly) NSComboBox *nodeBox;
// A node chosen from the list: whether its list says a callsign login may post spots (false: a password, registration,
// or a skimmer feed).
@property(nonatomic, copy) void (^onNodeChosen)(bool takesSpots);
- (void)load:(const spotfeeds::ClusterNode &)node;
- (spotfeeds::ClusterNode)node;  // id and switch left for the caller
@end

@implementation ADIFNodeForm {
    NSStackView *_view;
    NSTextField *_name, *_login, *_commands;
    NSPopUpButton *_insert;
    NSButton *_noSkimmer;
}

- (instancetype)initWithPrefix:(NSString *)prefix {
    if (!(self = [super init])) return nil;
    _name = [NSTextField textFieldWithString:@""];
    _name.placeholderString = T(@"the node's call, or a name of your own");
    _name.identifier = [prefix stringByAppendingString:@".nodename"];
    _nodeBox = [[NSComboBox alloc] initWithFrame:NSZeroRect];
    _nodeBox.placeholderString = T(@"host:port");
    _nodeBox.identifier = [prefix stringByAppendingString:@".node"];
    _nodeBox.numberOfVisibleItems = 14;
    NSMutableArray *tips = [NSMutableArray array];
    for (size_t i = 0; i < spotfeeds::kNodeCount; ++i) {
        const spotfeeds::Node &n = spotfeeds::kNodes[i];
        NSString *node = [NSString stringWithFormat:@"%s:%d", n.host, n.port];
        [_nodeBox addItemWithObjectValue:node];
        [tips addObject:[NSString stringWithFormat:@"%@ (%s, %s): %@", node, n.call, n.software, T(@(n.note))]];
    }
    _nodeBox.toolTip = [tips componentsJoinedByString:@"\n"];
    _nodeBox.delegate = self;
    _login = [NSTextField textFieldWithString:@""];
    _login.placeholderString = T(@"your callsign (Your Station)");
    _login.identifier = [prefix stringByAppendingString:@".login"];
    _commands = [NSTextField textFieldWithString:@""];
    _commands.placeholderString = T(@"optional, e.g. set/skimmer");
    _commands.toolTip = T(@"Commands to send after logging in, \";\" between them; they're the node's own (see its help)");
    _commands.identifier = [prefix stringByAppendingString:@".commands"];
    // Commands to choose spots, as each software documents them.
    _insert = [[NSPopUpButton alloc] initWithFrame:NSZeroRect pullsDown:YES];
    [_insert addItemWithTitle:T(@"Insert Command")];
    for (size_t i = 0; i < spotfeeds::kNodeCommandCount; ++i) {
        const spotfeeds::NodeCommand &c = spotfeeds::kNodeCommands[i];
        [_insert addItemWithTitle:[NSString stringWithFormat:@"%s: %s (%@)", c.software, c.command, T(@(c.what))]];
        _insert.lastItem.representedObject = @(c.command);
    }
    _insert.target = self;
    _insert.action = @selector(insertCommand:);
    _insert.identifier = [prefix stringByAppendingString:@".insert"];
    _insert.toolTip = T(@"Commands the node's software documents for choosing its spots (CC Cluster from NG3K's list; DXSpider from its command "
                        @"reference). Use the ones for your node's software: its card in the list says which.");
    _noSkimmer = [ADIFWrappingCheckbox boxWithTitle:@"Leave out skimmer spots (a spotter ending -#, as the Reverse Beacon Network's are)"
                                             target:nil
                                             action:nil];
    _noSkimmer.identifier = [prefix stringByAppendingString:@".noskimmer"];
    // The menu stays narrow (its items are long): the commands field has the room.
    [_insert.widthAnchor constraintEqualToConstant:150].active = YES;
    [_insert setContentCompressionResistancePriority:NSLayoutPriorityRequired forOrientation:NSLayoutConstraintOrientationHorizontal];
    [_commands setContentHuggingPriority:1 forOrientation:NSLayoutConstraintOrientationHorizontal];
    NSStackView *commandsRow = [NSStackView stackViewWithViews:@[ _commands, _insert ]];
    commandsRow.spacing = 6;
    // Settings' rows (no notes: each field's placeholder and tooltip say the rest), the skimmer box under them (it belongs to the node).
    _view = [NSStackView stackViewWithViews:@[ settingRow(T(@"Name"), nil, nil, @[ steady(_name) ]),
                                               settingRow(T(@"Node"), nil, nil, @[ steady(_nodeBox) ]),
                                               settingRow(T(@"Login"), nil, nil, @[ steady(_login) ]),
                                               settingRow(T(@"Then send"), nil, nil, @[ steady(commandsRow) ]), _noSkimmer ]];
    _view.orientation = NSUserInterfaceLayoutOrientationVertical;
    _view.alignment = NSLayoutAttributeLeading;
    _view.spacing = 8;
    for (NSView *v in _view.arrangedSubviews) [v.widthAnchor constraintEqualToAnchor:_view.widthAnchor].active = YES;
    return self;
}

- (NSView *)view {
    return _view;
}

- (void)comboBoxSelectionDidChange:(NSNotification *)note {
    NSInteger i = _nodeBox.indexOfSelectedItem;
    if (i >= 0 && (size_t)i < spotfeeds::kNodeCount && self.onNodeChosen) self.onNodeChosen(spotfeeds::kNodes[i].takesSpots);
}

- (void)insertCommand:(NSPopUpButton *)sender {
    NSString *cmd = sender.selectedItem.representedObject;
    if (!cmd.length) return;
    NSString *now = [_commands.stringValue stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
    _commands.stringValue = now.length ? [now stringByAppendingFormat:@"; %@", cmd] : cmd;
}

- (void)load:(const spotfeeds::ClusterNode &)n {
    _name.stringValue = ADIFString(n.name);
    _nodeBox.stringValue = n.host.empty() ? @"" : [NSString stringWithFormat:@"%s:%d", n.host.c_str(), n.port];
    _login.stringValue = ADIFString(n.login);
    _commands.stringValue = ADIFString(n.commands);
    _noSkimmer.state = n.noSkimmer ? NSControlStateValueOn : NSControlStateValueOff;
}

- (spotfeeds::ClusterNode)node {
    spotfeeds::ClusterNode n;
    auto trimmed = ^(NSString *s) { return ADIFStd([s stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet]); };
    // "host:port", or a host alone (telnet's own port, 23).
    std::string node = trimmed(_nodeBox.stringValue);
    size_t colonAt = node.rfind(':');
    if (colonAt != std::string::npos && colonAt + 1 < node.size() && node.find_first_not_of("0123456789", colonAt + 1) == std::string::npos)
        n.host = node.substr(0, colonAt), n.port = std::atoi(node.c_str() + colonAt + 1);
    else
        n.host = node, n.port = node.empty() ? 0 : 23;
    n.name = trimmed(_name.stringValue);
    if (n.name.empty())  // a node from the list: its call
        for (size_t i = 0; i < spotfeeds::kNodeCount; ++i)
            if (adif::equalsNoCase(n.host, spotfeeds::kNodes[i].host) && n.port == spotfeeds::kNodes[i].port) n.name = spotfeeds::kNodes[i].call;
    n.login = trimmed(_login.stringValue);
    n.commands = trimmed(_commands.stringValue);
    n.noSkimmer = _noSkimmer.state == NSControlStateValueOn;
    return n;
}

@end

namespace {

// The cards' order, as dragged ("spothole,psk,node.c1,..."): the keys in that order, and any not in it (a new node, an account set up)
// after them, in their own order.
NSArray<NSString *> *spotOrder(NSArray<NSString *> *keys) {
    NSMutableArray<NSString *> *out = [NSMutableArray array];
    for (NSString *k in [ADIFString(settings::spotsOrder.get()) componentsSeparatedByString:@","])
        if ([keys containsObject:k] && ![out containsObject:k]) [out addObject:k];
    for (NSString *k in keys)
        if (![out containsObject:k]) [out addObject:k];
    return out;
}

// The cards' keys in their natural order: the two always there, the nodes, then ClubsOTA and HRDLog.net.
NSArray<NSString *> *naturalSpotKeys(const spotfeeds::Config &c) {
    NSMutableArray<NSString *> *keys = [NSMutableArray arrayWithObjects:@"spothole", @"psk", nil];
    for (const spotfeeds::ClusterNode &n : c.clusters) [keys addObject:[@"node." stringByAppendingString:ADIFString(n.id)]];
    if (c.clubsotaShown) [keys addObject:@"clubsota"];
    if (c.hrdlogShown) [keys addObject:@"hrdlog"];
    return keys;
}

}  // namespace

#pragma mark - The page

@implementation ADIFSpotSourcesPage {
    NSStackView *_spotsView;
    NSSwitch *_spotsSpothole, *_spotsPsk, *_spotsClubsota, *_spotsHrdlog;  // the sources' switches (the nodes' are below)
    NSMutableDictionary<NSString *, NSSwitch *> *_spotsNodeSwitches;    // each node's, by its id
    ADIFCardColumn *_spotsCards;                                    // a card a source, rebuilt by rebuildSpotCards
    NSMutableDictionary<NSString *, ADIFSourceCard *> *_spotCards;   // the cards, by key
    NSButton *_spotsAdd;                                            // Add... in the heading
    NSMutableDictionary<NSString *, NSArray<ADIFCapabilityPill *> *> *_spotsPills;  // what each source does, and whether it can now
    NSButton *_spotsSpotholePrograms, *_spotsSpotholeDx, *_spotsPskSave;
    NSMutableDictionary<NSString *, ADIFNodeForm *> *_spotsNodeForms;  // each node card's form, by node id
    NSMutableDictionary<NSString *, NSButton *> *_spotsNodePost;       // each node card's "may post" box
    NSPopUpButton *_spotsClubsotaWhich;
    NSWindow *_spotsAddSheet;                                       // Add Spot Source
    ADIFNodeForm *_spotsAddForm;
    NSButton *_spotsAddPost;
    NSView *_spotsAddChooser, *_spotsAddFormView;
    NSTextField *_spotsAddProblem;
    NSTextField *_spotsEmail, *_spotsStatus;
    NSPopUpButton *_spotsPskQuery;
    NSTextField *_spotsPskArea;
    NSTextField *_spotsPskCall;
    NSMutableDictionary<NSString *, NSString *> *_spotsPskShown;  // what fillSpots last put in each of PSKReporter's fields, by identifier
    NSMutableDictionary<NSString *, NSString *> *_spotsBasis;     // what each card was made from (spotBasis:), by key
    id _spotsObserver;
}

- (NSArray<NSView *> *)sections {
    NSStackView *spotsGroup = [self spotsSection];
    [self registerGroup:spotsGroup];
    return @[ spotsGroup ];
}

- (NSStackView *)spotsSection {
    // What spotting is, for someone new to it; the i says more. From DXSpider's user manual (v1.51) and its RBN page
    // (2025-02-08), the RBN's Telnet servers page, WSJT-X's user guide, CQ WW's 2026 rules and POTA's rules (2026-10-04).
    NSView *help = explained(
        @"A spot says a station is on the air now: its call and frequency, posted by someone who heard it. Spot sources bring "
        @"spots to the Map and to Spots & Hunting; some also take the spots you post. Drag the cards into the order you want: "
        @"New QSO posts your spots to the first DX cluster node that takes them (Used for spotting).",
        @"DX cluster spots are posted by operators to a DX cluster node; each node passes them on to the nodes it is linked to, so "
        @"a spot posted to one reaches the network. Skimmer spots come from the Reverse Beacon Network (RBN): receivers that decode "
        @"CW, RTTY and FT8 and spot every station calling CQ. They are decoded by machine (their spotter's call ends in -#), and "
        @"there are tens of thousands an hour, so turn them on at a node (its set/skimmer command) rather than from the RBN itself, "
        @"whose servers are meant for clusters. Program spots are activators at parks, summits and other places (POTA, WWFF, "
        @"SOTA…), which Spothole and ClubsOTA gather. Reception reports (PSKReporter) are what digital-mode programs decoded, "
        @"sent by themselves: who hears whom, not spots.\n\nPosting: spot other stations, not yourself, on a DX cluster; contests "
        @"have their own rules (CQ WW's forbid self-spotting, and skimmer spots are for assisted entries). POTA asks activators "
        @"to spot themselves on its own site, which ClubsOTA does for its programme.");
    help.identifier = @"settings.spots.help";
    _spotsSpothole = [self cardToggle];
    _spotsSpothole.identifier = @"settings.spots.spothole";
    _spotsPsk = [self cardToggle];
    _spotsPsk.identifier = @"settings.spots.psk";
    _spotsClubsota = [self cardToggle];
    _spotsClubsota.identifier = @"settings.spots.clubsota";
    _spotsHrdlog = [self cardToggle];
    _spotsHrdlog.identifier = @"settings.spots.hrdlog";
    _spotsNodeSwitches = [NSMutableDictionary dictionary];
    _spotsNodeForms = [NSMutableDictionary dictionary];
    _spotsNodePost = [NSMutableDictionary dictionary];
    _spotCards = [NSMutableDictionary dictionary];
    _spotsCards = reorderableList(@"settings.spots.cards");
    __weak ADIFSpotSourcesPage *panel = self;
    _spotsCards.onOrderChanged = ^{ [panel refreshSpotPostingPills]; };  // Used for spotting follows a card being dragged
    _spotsCards.onDropped = ^(ADIFCard *) { [panel spotCardsReordered]; };
    _spotsAdd = [NSButton buttonWithTitle:label(@"settings.spots", @"settings.spots.add") target:self action:@selector(showAddSpotSource:)];
    _spotsAdd.identifier = @"settings.spots.add";
    if (!_spotsObserver)  // off screen, in Settings or in its panel: Settings' refresh fills it (fillSpots) when either is shown
        _spotsObserver = ui::observe(ADIFSpotsChangedNotification, nil, self, ^(NSNotification *) {
            ADIFSpotSourcesPage *me = panel;
            NSWindow *w = me ? me->_spotsCards.window : nil;  // the cards: in the section panel's window while it holds them
            if (w.visible || w.miniaturized) [me fillSpotsStatus];
        });
    // Spothole's settings: which of its spots to ask for.
    _spotsSpotholePrograms = [ADIFWrappingCheckbox boxWithTitle:settingssearch::title(entries(), @"settings.spots",
                                                                                      @"settings.spots.spotholeprograms")
                                                         target:self
                                                         action:@selector(spotsChanged:)];
    _spotsSpotholePrograms.identifier = @"settings.spots.spotholeprograms";
    _spotsSpotholeDx = [ADIFWrappingCheckbox boxWithTitle:settingssearch::title(entries(), @"settings.spots", @"settings.spots.spotholedx")
                                                   target:self
                                                   action:@selector(spotsChanged:)];
    _spotsSpotholeDx.identifier = @"settings.spots.spotholedx";
    // PSKReporter's: whose reports.
    _spotsPskQuery = [[NSPopUpButton alloc] initWithFrame:NSZeroRect pullsDown:NO];
    for (NSString *q in pskQueries()) [_spotsPskQuery addItemWithTitle:T(q)];
    _spotsPskQuery.target = self, _spotsPskQuery.action = @selector(spotsChanged:);
    _spotsPskQuery.toolTip =
        T(@"My callsign: the stations that heard you, and the ones your station heard if your program uploads what it hears "
          @"(WSJT-X: Enable PSK Reporter Spotting). Around my grid square: what stations in your 4-character square heard, "
          @"and who heard them, so there is something to see when you aren't on the air. My ARRL section's region and My state: "
          @"reports with a station in that state, or in the states of the section's ARRL division (PSKReporter can't be asked by "
          @"state, so the live feed is asked for the squares over it and the reports are kept to it)");
    _spotsPskQuery.identifier = @"settings.spots.pskquery";
    _spotsPskCall = [NSTextField textFieldWithString:@""];
    _spotsPskCall.placeholderString = settingssearch::hint(entries(), @"settings.spots", @"settings.spots.pskcall");
    _spotsPskCall.toolTip = T(@"The callsign whose reception reports PSKReporter gives: your own (Your Station) when empty, or another one: a "
                              @"club station, a portable call, or a friend's");
    _spotsPskCall.identifier = @"settings.spots.pskcall";
    _spotsPskArea = [NSTextField textFieldWithString:@""];
    _spotsPskArea.placeholderString = settingssearch::hint(entries(), @"settings.spots", @"settings.spots.pskarea");
    _spotsPskArea.toolTip =
        T(@"The state (WI) or ARRL section (WI, EMA, STX) for My state and My ARRL section's region; empty is where Your Station's "
          @"grid square is");
    _spotsPskArea.identifier = @"settings.spots.pskarea";
    _spotsEmail = [NSTextField textFieldWithString:@""];
    _spotsEmail.placeholderString = settingssearch::hint(entries(), @"settings.spots", @"settings.spots.email");
    _spotsEmail.toolTip = T(@"PSKReporter asks the programs that query it often for a contact email address (appcontact), in case of a problem. "
                            @"Leave it empty to send none.");
    _spotsEmail.identifier = @"settings.spots.email";
    _spotsPskSave = [NSButton buttonWithTitle:label(@"settings.spots", @"settings.spots.save") target:self action:@selector(spotsChanged:)];
    _spotsPskSave.identifier = @"settings.spots.save";
    // ClubsOTA's: which of its spots.
    _spotsClubsotaWhich = [[NSPopUpButton alloc] initWithFrame:NSZeroRect pullsDown:NO];
    for (NSString *b in clubsotaBoards()) [_spotsClubsotaWhich addItemWithTitle:T(b)];
    _spotsClubsotaWhich.target = self, _spotsClubsotaWhich.action = @selector(spotsChanged:);
    _spotsClubsotaWhich.identifier = @"settings.spots.clubsotawhich";
    _spotsClubsotaWhich.toolTip = T(@"ClubsOTA's own spots (with their clubs) and the RBN's, or its whole board, which adds POTA's spots: Spothole "
                                    @"brings those too, so the Map would have them twice");
    _spotsView = sectionGroup(groupTitle(@"settings.spots"), @"antenna.radiowaves.left.and.right", @[ help, _spotsCards ], @"settings.spots",
                              NO, _spotsAdd);
    [self fillSpots];
    return _spotsView;
}

// A spot source card's switch (the size every switch here is).
- (NSSwitch *)cardToggle {
    return [self toggleWithAction:@selector(spotsChanged:)];
}

namespace settingsinternal {

// A pill of what a source does; its state and tooltip are fillSpotsPills'.
ADIFCapabilityPill *sourcePill(NSString *title, NSString *symbol, NSString *ident) {
    ADIFCapabilityPill *p = [ADIFCapabilityPill pillWithTitle:T(title) symbol:symbol];
    p.identifier = ident;
    return p;
}

}  // namespace settingsinternal

#pragma mark - The cards and their order

// The cards' order, as dragged (the function spotOrder above).
- (NSArray<NSString *> *)spotOrder:(NSArray<NSString *> *)keys {
    return spotOrder(keys);
}


// What each card is made from, by key: a card whose basis is unchanged is kept as it is, with what is typed in it and not saved. A node's
// is what its form, its "may post" box, its title and its pills' identifiers show (its switch is set from what is saved anyway);
// ClubsOTA's, whether it has its account and was added.
- (NSDictionary<NSString *, NSString *> *)spotBasis:(const spotfeeds::Config &)c {
    NSMutableDictionary<NSString *, NSString *> *basis = [NSMutableDictionary dictionaryWithDictionary:@{@"spothole" : @"", @"psk" : @""}];
    for (const spotfeeds::ClusterNode &n : c.clusters) {
        std::string b = n.name + '\x1F' + n.host + '\x1F' + std::to_string(n.port) + '\x1F' + n.login + '\x1F' + n.commands + '\x1F' +
                        (n.noSkimmer ? "1" : "0") + (n.post ? "1" : "0") + (&n == &c.clusters.front() ? "1" : "0");
        basis[[@"node." stringByAppendingString:ADIFString(n.id)]] = ADIFString(b);
    }
    if (c.clubsotaShown)
        basis[@"clubsota"] = [NSString stringWithFormat:@"%d%d", settingsstatus::accountUser("clubsota") != nil, (int)c.clubsotaAdded];
    if (c.hrdlogShown) basis[@"hrdlog"] = @"";
    return basis;
}

// The cards in their order. A card whose basis (spotBasis:) is as it was is kept, with what is typed in it and not saved; one that is
// new, or whose saved settings changed (its own Save), is made; one whose source has gone is removed. A card that was open stays open.
// Nothing changes while a card is being dragged.
- (void)rebuildSpotCards {
    if (ADIFCardColumn.liftedCard) return;
    spotfeeds::Config c = spotfeeds::config();
    NSDictionary<NSString *, NSString *> *basis = [self spotBasis:c];
    NSMutableDictionary<NSString *, ADIFSourceCard *> *made = [NSMutableDictionary dictionary];
    NSMutableDictionary<NSString *, NSArray<ADIFCapabilityPill *> *> *keptPills = [NSMutableDictionary dictionary];
    NSMutableSet<NSString *> *open = [NSMutableSet set];
    for (NSString *k in [_spotCards.allKeys copy]) {
        if (basis[k] && _spotsBasis[k] && [basis[k] isEqualToString:_spotsBasis[k]]) {
            made[k] = _spotCards[k], keptPills[k] = _spotsPills[k];
            continue;
        }
        if (_spotCards[k].expanded) [open addObject:k];
        [_spotCards[k] removeFromSuperview];
        if ([k hasPrefix:@"node."]) {
            NSString *idStr = [k substringFromIndex:5];
            [_spotsNodeSwitches removeObjectForKey:idStr];
            [_spotsNodeForms removeObjectForKey:idStr];
            [_spotsNodePost removeObjectForKey:idStr];
        }
    }
    [_spotCards removeAllObjects];
    _spotsPills = keptPills;
    _spotsBasis = [basis mutableCopy];
    for (const spotfeeds::ClusterNode &n : c.clusters)  // a kept node's switch, as saved
        _spotsNodeSwitches[ADIFString(n.id)].state = n.on ? NSControlStateValueOn : NSControlStateValueOff;
    auto needs = ^BOOL(NSString *key) { return made[key] == nil; };
    NSString *spots = N(@"Spots"), *spotting = N(@"Spotting"), *spotsSymbol = @"dot.radiowaves.left.and.right";

    if (needs(@"spothole")) {
        _spotsPills[@"spothole"] = @[ sourcePill(spots, spotsSymbol, @"settings.spots.capability.spothole.spots") ];
        made[@"spothole"] = [[ADIFSourceCard alloc] initWithKey:@"spothole"
            title:settingssearch::title(entries(), @"settings.spots", @"settings.spots.spothole")
            subtitle:label(@"settings.spots", @"settings.spots.card.spothole")
            symbol:@"antenna.radiowaves.left.and.right" toggle:_spotsSpothole pills:_spotsPills[@"spothole"]
            about:T(@"Spothole gathers spots from the DX clusters and from outdoor programs (POTA, WWFF, GMA, WWBOTA, IOTA and many more) in one "
                    @"place. ADIF Lint reads them every 2 minutes, as Spothole asks of programs, and never posts to it.")
            details:T(@"spothole.app, by M0TRT and contributors. SOTA's spots are left out: SOTA's terms don't allow software like this to use "
                      @"them without approval.")
            body:@[ _spotsSpotholePrograms, _spotsSpotholeDx ]];
    }

    if (needs(@"psk")) {
        _spotsPills[@"psk"] = @[ sourcePill(N(@"Reports"), @"waveform.path.ecg", @"settings.spots.capability.psk.reports") ];
        made[@"psk"] = [[ADIFSourceCard alloc] initWithKey:@"psk" title:settingssearch::title(entries(), @"settings.spots", @"settings.spots.psk")
            subtitle:label(@"settings.spots", @"settings.spots.card.psk")
            symbol:@"waveform.path.ecg" toggle:_spotsPsk pills:_spotsPills[@"psk"]
            about:T(@"Reception reports, not spots: programs such as WSJT-X send what they decode, by themselves (in WSJT-X, Settings, Reporting, "
                    @"Enable PSK Reporter Spotting). They show who hears whom, your own signal included, and how well. ADIF Lint asks at most "
                    @"every 5 minutes, as PSKReporter asks, and follows its live feed.")
            details:nil
            body:@[ settingRow(label(@"settings.spots", @"settings.spots.pskquery"), nil, nil, @[ steady(_spotsPskQuery) ]),
                    settingRow(label(@"settings.spots", @"settings.spots.pskcall"), nil, nil, @[ steady(_spotsPskCall) ]),
                    settingRow(label(@"settings.spots", @"settings.spots.pskarea"), nil, nil, @[ steady(_spotsPskArea) ]),
                    // Why an email address: the label alone doesn't say, so its tooltip's words are its note.
                    withNoteBelow(settingRow(label(@"settings.spots", @"settings.spots.email"), _spotsEmail.toolTip, nil, @[ steady(_spotsEmail) ])),
                    _spotsPskSave ]];
    }

    for (const spotfeeds::ClusterNode &n : c.clusters) {
        NSString *idStr = ADIFString(n.id), *key = [@"node." stringByAppendingString:idStr];
        if (!needs(key)) continue;
        bool first = &n == &c.clusters.front();  // the first node's pills are settings.spots.capability.cluster.*, the others' node.<id>.*
        _spotsPills[key] = @[ sourcePill(spots, spotsSymbol,
                                         first ? @"settings.spots.capability.cluster.spots" : [key stringByAppendingString:@".spots"]),
                              sourcePill(spotting, @"megaphone",
                                         first ? @"settings.spots.capability.cluster.spotting" : [key stringByAppendingString:@".spotting"]) ];
        NSSwitch *toggle = [self cardToggle];
        toggle.identifier = [@"settings.spots.switch." stringByAppendingString:idStr];
        toggle.state = n.on ? NSControlStateValueOn : NSControlStateValueOff;
        _spotsNodeSwitches[idStr] = toggle;
        ADIFNodeForm *form = [[ADIFNodeForm alloc] initWithPrefix:[@"settings.spots." stringByAppendingString:idStr]];
        [form load:n];
        _spotsNodeForms[idStr] = form;
        NSButton *post = [ADIFWrappingCheckbox boxWithTitle:@"New QSO may post my spots to this node" target:nil action:nil];
        post.identifier = [NSString stringWithFormat:@"settings.spots.%@.post", idStr];
        post.state = n.post ? NSControlStateValueOn : NSControlStateValueOff;
        post.toolTip = T(@"Some nodes take spots only from users with a password or a registration on their site: leave this off for them. "
                         @"Spots go to the first node in the list that has it on.");
        _spotsNodePost[idStr] = post;
        NSButton *save = [NSButton buttonWithTitle:T(@"Save") target:self action:@selector(spotsNodeSave:)];
        save.identifier = [NSString stringWithFormat:@"settings.spots.%@.save", idStr];
        NSButton *remove = [NSButton buttonWithTitle:T(@"Remove") target:self action:@selector(spotsNodeRemove:)];
        remove.identifier = [NSString stringWithFormat:@"settings.spots.%@.remove", idStr];
        ADIFWrapRow *buttons = trailingButtons(@[ save, remove ]);
        std::string where = n.host + ":" + std::to_string(n.port);
        std::string software;
        for (size_t i = 0; i < spotfeeds::kNodeCount; ++i)
            if (adif::equalsNoCase(n.host, spotfeeds::kNodes[i].host) && n.port == spotfeeds::kNodes[i].port)
                software = spotfeeds::kNodes[i].software;
        NSString *subtitle = software.empty() ? TF(@"DX cluster node, {node}", @{@"node" : ADIFString(where)})
                                              : TF(@"DX cluster node, {node} ({software})",
                                                   @{@"node" : ADIFString(where), @"software" : ADIFString(software)});
        made[key] = [[ADIFSourceCard alloc] initWithKey:key title:ADIFString(n.label()) subtitle:subtitle symbol:@"network" toggle:toggle
            pills:_spotsPills[key]
            about:T(@"A DX cluster node: you log in with your callsign, and it sends you the spots its users post and those of the nodes it is "
                    @"linked to. A spot you post goes to every linked node. Its software's commands choose what it sends you, such as skimmer "
                    @"(RBN) spots: Insert Command has them.")
            details:T(@"ADIF Lint never logs in with a password: a node that asks for one is stopped. Spots arrive as the node sends them, "
                      @"while the Map shows spots or the Spots panel shows. The connection is plain telnet, as DX clusters are.")
            body:@[ form.view, post, buttons ]];
        form.onNodeChosen = ^(bool takesSpots) { post.state = takesSpots ? NSControlStateValueOn : NSControlStateValueOff; };
    }

    if (c.clubsotaShown && needs(@"clubsota")) {
        bool account = settingsstatus::accountUser("clubsota") != nil;
        NSMutableArray *pills = [NSMutableArray arrayWithObject:sourcePill(spots, spotsSymbol, @"settings.spots.capability.clubsota.spots")];
        if (account) [pills addObject:sourcePill(spotting, @"megaphone", @"settings.spots.capability.clubsota.spotting")];
        _spotsPills[@"clubsota"] = pills;
        // Which spots: the choice says what each brings, its note why the whole board brings POTA's twice (its tooltip's words: the name
        // alone doesn't say it).
        NSMutableArray<NSView *> *body = [NSMutableArray arrayWithObject:withNoteBelow(settingRow(
            label(@"settings.spots", @"settings.spots.clubsotawhich"), _spotsClubsotaWhich.toolTip, nil, @[ steady(_spotsClubsotaWhich) ]))];
        NSMutableArray<NSView *> *buttons = [NSMutableArray array];
        if (account) {
            NSButton *b = [NSButton buttonWithTitle:label(@"settings.spots", @"settings.spots.account.clubsota")
                                             target:self
                                             action:@selector(spotsAccount:)];
            b.identifier = @"settings.spots.account.clubsota";
            [buttons addObject:b];
        }
        if (c.clubsotaAdded && !account) {
            NSButton *b = [NSButton buttonWithTitle:label(@"settings.spots", @"settings.spots.clubsota.remove")
                                             target:self
                                             action:@selector(spotsClubsotaRemove:)];
            b.identifier = @"settings.spots.clubsota.remove";
            [buttons addObject:b];
        }
        if (buttons.count) [body addObject:trailingButtons(buttons)];
        made[@"clubsota"] = [[ADIFSourceCard alloc] initWithKey:@"clubsota"
            title:settingssearch::title(entries(), @"settings.spots", @"settings.spots.clubsota")
            subtitle:label(@"settings.spots", @"settings.spots.card.clubsota")
            symbol:@"leaf" toggle:_spotsClubsota pills:pills
            about:account ? T(@"Spots of park activations from ClubsOTA, an independent club awards programme, every minute. With its account, "
                              @"New QSO can spot you on it while you activate a park (Myself, on ClubsOTA).")
                          : T(@"Spots of park activations from ClubsOTA, an independent club awards programme, every minute; no token needed. "
                              @"Its account (Accounts) adds spotting yourself while you activate.")
            details:T(@"clubsota.app; park data is provided by Parks on the Air®, and ClubsOTA is not affiliated with it.")
            body:body];
    }

    if (c.hrdlogShown && needs(@"hrdlog")) {
        _spotsPills[@"hrdlog"] = @[ sourcePill(N(@"On Air"), @"megaphone", @"settings.spots.capability.hrdlog.spotting") ];
        NSButton *b = [NSButton buttonWithTitle:label(@"settings.spots", @"settings.spots.account.hrdlog")
                                         target:self
                                         action:@selector(spotsAccount:)];
        b.identifier = @"settings.spots.account.hrdlog";
        made[@"hrdlog"] = [[ADIFSourceCard alloc] initWithKey:@"hrdlog"
            title:settingssearch::title(entries(), @"settings.spots", @"settings.spots.hrdlog")
            subtitle:label(@"settings.spots", @"settings.spots.card.hrdlog")
            symbol:@"dot.radiowaves.up.forward" toggle:_spotsHrdlog pills:_spotsPills[@"hrdlog"]
            about:T(@"Not spots: HRDLog.net On Air shows your frequency, mode and rig on hrdlog.net while you operate. New QSO offers it in Spot "
                    @"when logging (My frequency, on HRDLog.net On Air). It has nothing to set here; its callsign and upload code are its account's.")
            details:nil body:@[ b ]];
    }

    // Every card out of the column's order, the kept ones still its subviews (the keyboard stays in a field being typed in), then each
    // in its place.
    for (NSView *v in [_spotsCards.arrangedSubviews copy]) [_spotsCards removeArrangedSubview:v];
    for (NSString *key in [self spotOrder:made.allKeys.count ? [self naturalSpotKeys:c] : @[]]) {
        ADIFSourceCard *card = made[key];
        if (!card) continue;
        _spotCards[key] = card;
        BOOL fresh = card.superview != _spotsCards;
        [_spotsCards addArrangedSubview:card];
        if (fresh) [card.widthAnchor constraintEqualToAnchor:_spotsCards.widthAnchor].active = YES;
        if ([open containsObject:key]) [card setExpanded:YES];
    }
}

// The cards' keys in their natural order (the function naturalSpotKeys above).
- (NSArray<NSString *> *)naturalSpotKeys:(const spotfeeds::Config &)c {
    return naturalSpotKeys(c);
}

// The cards' keys in their order on screen.
- (NSArray<NSString *> *)spotKeysShown {
    NSMutableArray<NSString *> *keys = [NSMutableArray array];
    for (NSView *v in _spotsCards.arrangedSubviews)
        if ([v isKindOfClass:ADIFSourceCard.class]) [keys addObject:((ADIFSourceCard *)v).key];
    return keys;
}

// The settings with the nodes in the cards' order on screen; NO when the cards don't show every node.
- (BOOL)config:(spotfeeds::Config *)c inOrderShown:(NSArray<NSString *> *)keys {
    std::vector<spotfeeds::ClusterNode> ordered;
    for (NSString *k in keys)
        if ([k hasPrefix:@"node."])
            for (const spotfeeds::ClusterNode &n : c->clusters)
                if (n.id == ADIFStd([k substringFromIndex:5])) ordered.push_back(n);
    if (ordered.size() != c->clusters.size()) return NO;
    c->clusters = ordered;
    return YES;
}

// The cards were dropped or moved: their order is kept, and the nodes take it (the first that takes spots is Used for spotting).
- (void)spotCardsReordered {
    NSArray<NSString *> *keys = [self spotKeysShown];
    settings::spotsOrder.set(ADIFStd([keys componentsJoinedByString:@","]));
    spotfeeds::Config c = spotfeeds::config();
    if ([self config:&c inOrderShown:keys]) spotfeeds::setConfig(c);
    [self fillSpotsPills];
}

// A card is being dragged: the pills as the order on screen would make them (Used for spotting follows it), nothing kept until it is
// dropped (spotCardsReordered), so a drag writes ADIFLint.ini once.
- (void)refreshSpotPostingPills {
    spotfeeds::Config c = spotfeeds::config();
    [self config:&c inOrderShown:[self spotKeysShown]];
    [self fillSpotsPillsFor:c];
}

- (void)spotsAccount:(NSButton *)sender {
    NSString *prefix = @"settings.spots.account.";
    if ([sender.identifier hasPrefix:prefix]) [self.settings.accounts showIntegration:[sender.identifier substringFromIndex:prefix.length]];
}

#pragma mark - The state and pills of each card

- (void)fillSpots {
    spotfeeds::Config c = spotfeeds::config();
    _spotsSpothole.state = c.spothole ? NSControlStateValueOn : NSControlStateValueOff;
    _spotsPsk.state = c.psk ? NSControlStateValueOn : NSControlStateValueOff;
    _spotsClubsota.state = c.clubsota ? NSControlStateValueOn : NSControlStateValueOff;
    _spotsHrdlog.state = c.hrdlog ? NSControlStateValueOn : NSControlStateValueOff;
    _spotsSpotholePrograms.state = c.spotholePrograms ? NSControlStateValueOn : NSControlStateValueOff;
    _spotsSpotholeDx.state = c.spotholeDx ? NSControlStateValueOn : NSControlStateValueOff;
    [_spotsPskQuery selectItemAtIndex:c.pskQuery];
    // PSKReporter's fields are kept by its Save: one typed in since it was filled (its text unlike what was put there) is left as it is.
    if (!_spotsPskShown) _spotsPskShown = [NSMutableDictionary dictionary];
    for (NSArray *f in @[ @[ _spotsPskCall, ADIFString(c.pskCall) ], @[ _spotsPskArea, ADIFString(c.pskArea) ],
                          @[ _spotsEmail, ADIFString(c.email) ] ]) {
        NSTextField *field = f[0];
        NSString *shown = _spotsPskShown[field.identifier];
        if (shown && ![field.stringValue isEqualToString:shown]) continue;
        field.stringValue = f[1];
        _spotsPskShown[field.identifier] = f[1];
    }
    [_spotsClubsotaWhich selectItemAtIndex:c.clubsotaBoard ? 1 : 0];
    [self rebuildSpotCards];
    [self fillSpotsStatus];
    [self summarize];
}

// Each card's state pill (Off; Ready; Connecting, or Asking; Connected, or Receiving; Not answering) and its status line.
- (void)fillSpotsStatus {
    SIGNPOST_INTERVAL(signposts::settings(), "fillSpotsStatus");  // the harness counts it while Settings is closed
    spotfeeds::Config c = spotfeeds::config();
    for (NSString *key in _spotCards) {
        ADIFSourceCard *card = _spotCards[key];
        BOOL on = card.toggle.state == NSControlStateValueOn;
        std::string k = ADIFStd(key);
        int state = on ? spotfeeds::sourceState(k) : 0;
        bool node = [key hasPrefix:@"node."];
        NSString *text = !on ? T(@"Off")
                         : state == 1 ? (node ? T(@"Connecting") : T(@"Asking"))
                         : state == 2 ? (node ? T(@"Connected") : T(@"Receiving"))
                         : state == 3 ? (node ? T(@"Not answering") : T(@"Not answering"))
                                      : T(@"Ready");
        card.statePill.stringValue = text;
        card.statePill.positive = state == 2;
        card.statePill.failed = state == 3;
        NSString *waits = T(@"It starts when the Map shows spots (Map, Spots, Show) or the Spots panel shows.");
        card.statePill.toolTip = !on                                                ? T(@"Switched off: switch it on to use it.")
                                 : state == 0 && ![key isEqualToString:@"hrdlog"] ? waits
                                                                                 : nil;
        std::string st = spotfeeds::sourceStatus(k);
        card.statusLine.stringValue = ADIFString(st);
    }
    _spotsStatus = _spotCards[@"psk"].statusLine;
    [self fillSpotsPills];
}

// Each source's pills: off with its switch; waiting for what it needs; else ready. The node New QSO posts to says Used
// for spotting, as Look up's callbook says Used for lookup.
- (void)fillSpotsPills {
    [self fillSpotsPillsFor:spotfeeds::config()];
}

// The same for these settings (the nodes in the order a drag shows).
- (void)fillSpotsPillsFor:(const spotfeeds::Config &)c {
    NSString *call = ADIFString(settings::stationCall.get()), *grid = ADIFString(settings::stationGrid.get());
    auto set = ^(NSString *key, NSUInteger i, BOOL on, NSString *needs, NSString *use) {
        NSArray<ADIFCapabilityPill *> *pills = self->_spotsPills[key];
        if (i >= pills.count) return;
        ADIFCapabilityPill *p = pills[i];
        p.state = !on ? ADIFCapabilityOff : needs ? ADIFCapabilityNeeds : ADIFCapabilityReady;
        p.toolTip = !on ? [T(@"Off: switch it on to use it.") stringByAppendingFormat:@" %@", use]
                        : needs ? [needs stringByAppendingFormat:@" %@", use] : use;
    };
    NSString *spotholeNeeds =
        !c.spotholePrograms && !c.spotholeDx ? T(@"It needs its programs' spots or plain DX spots chosen (open its card).") : nil;
    set(@"spothole", 0, c.spothole, spotholeNeeds, T(@"Its spots on the Map's Spots layer, while it shows them."));
    int posting = c.postingNode();
    std::string postingName = posting >= 0 ? c.clusters[(size_t)posting].label() : "";
    for (size_t k = 0; k < c.clusters.size(); ++k) {
        const spotfeeds::ClusterNode &n = c.clusters[k];
        NSString *key = [@"node." stringByAppendingString:ADIFString(n.id)];
        NSString *needs = n.host.empty() ? T(@"It needs a node: open its card.")
                          : !n.login.empty() || call.length ? nil
                                                            : T(@"It logs in with your callsign: add it in Your Station, or a login in its card.");
        set(key, 0, n.on, needs, T(@"The node's spots on the Map's Spots layer, while it shows them."));
        NSArray<ADIFCapabilityPill *> *pills = _spotsPills[key];
        if (pills.count < 2) continue;
        ADIFCapabilityPill *p = pills[1];
        if ((int)k == posting && !needs) {  // the one New QSO posts to
            p.title = T(@"Used for spotting");
            p.state = ADIFCapabilityActive;
            p.toolTip = T(@"New QSO's Spot when logging posts the station you worked to this node, while it is connected: the first node "
                          @"in the list that takes your spots. A spot posted to one node reaches the nodes it is linked to.");
        } else {
            p.title = T(@"Spotting");
            if (!n.post) {
                p.state = ADIFCapabilityOff;
                p.toolTip = T(@"This node doesn't get your spots: New QSO may post to it is off in its card (some nodes take spots only "
                              @"with a password or a registration).");
            } else {
                set(key, 1, n.on, needs,
                    posting >= 0 ? TF(@"Your spots go to {node}, the first node in the list that takes them: drag this one above it to use it.",
                                      @{@"node" : ADIFString(postingName)})
                                 : T(@"New QSO's Spot when logging posts to the first node in the list that takes your spots."));
            }
        }
    }
    NSString *pskNeeds = c.pskQuery == 0 ? (c.pskCall.empty() && !call.length ? T(@"It needs a callsign: add it in Your Station, or in its card.")
                                                                              : nil)
                         : c.pskQuery == 1 ? (!grid.length ? T(@"It needs your grid square: add it in Your Station.") : nil)
                         : c.pskArea.empty() && !grid.length ? T(@"It needs a state or section (in its card), or your grid square in Your Station.")
                                                             : nil;
    set(@"psk", 0, c.psk, pskNeeds,
        T(@"Reception reports from PSKReporter on the Map's Spots layer: who heard whom, not spots or QSOs, fetched at most every five minutes."));
    set(@"clubsota", 0, c.clubsota, nil, T(@"ClubsOTA's spots on the Map's Spots layer (every minute while it shows them), and in Spots & Hunting."));
    set(@"clubsota", 1, c.clubsota, nil,
        T(@"New QSO's Spot when logging offers Myself, on ClubsOTA while you activate a park (its account's token)."));
    set(@"hrdlog", 0, c.hrdlog, nil, T(@"New QSO's Spot when logging offers My frequency, on HRDLog.net On Air (its account's upload code)."));
}

#pragma mark - Saving and removing

- (void)spotsChanged:(id)sender {
    spotfeeds::Config c = spotfeeds::config();
    c.spothole = _spotsSpothole.state == NSControlStateValueOn;
    c.spotholePrograms = _spotsSpotholePrograms.state == NSControlStateValueOn;
    c.spotholeDx = _spotsSpotholeDx.state == NSControlStateValueOn;
    c.psk = _spotsPsk.state == NSControlStateValueOn;
    c.pskQuery = (int)std::max<NSInteger>(0, _spotsPskQuery.indexOfSelectedItem);
    auto trimmed = ^(NSTextField *f) { return ADIFStd([f.stringValue stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet]); };
    c.email = trimmed(_spotsEmail);
    c.pskCall = ADIFStd([[_spotsPskCall.stringValue stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet] uppercaseString]);
    c.pskArea = ADIFStd([[_spotsPskArea.stringValue stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet] uppercaseString]);
    for (spotfeeds::ClusterNode &n : c.clusters)
        if (NSSwitch *s = _spotsNodeSwitches[ADIFString(n.id)]) n.on = s.state == NSControlStateValueOn;
    if (c.clubsotaShown) c.clubsota = _spotsClubsota.state == NSControlStateValueOn;
    c.clubsotaBoard = _spotsClubsotaWhich.indexOfSelectedItem == 1;
    if (c.hrdlogShown) c.hrdlog = _spotsHrdlog.state == NSControlStateValueOn;
    spotfeeds::setConfig(c);
    for (NSTextField *f in @[ _spotsPskCall, _spotsPskArea, _spotsEmail ]) _spotsPskShown[f.identifier] = f.stringValue;  // saved as they are
    [self fillSpotsStatus];
    [self summarize];
}

// The node's id from a button of its card ("settings.spots.c1.save").
static std::string nodeIdOf(NSButton *b) {
    NSArray<NSString *> *parts = [b.identifier componentsSeparatedByString:@"."];
    return parts.count >= 4 ? ADIFStd(parts[2]) : std::string();
}

// Save in a node's card: the node as its form says.
- (void)spotsNodeSave:(NSButton *)sender {
    std::string id = nodeIdOf(sender);
    ADIFNodeForm *form = _spotsNodeForms[ADIFString(id)];
    ADIFSourceCard *card = _spotCards[[@"node." stringByAppendingString:ADIFString(id)]];
    if (!form) return;
    spotfeeds::ClusterNode n = [form node];
    if (n.host.empty() || n.port <= 0) {
        card.statusLine.stringValue = T(@"Choose a node from the list, or type its host and port (host:port).");
        return;
    }
    spotfeeds::Config c = spotfeeds::config();
    for (spotfeeds::ClusterNode &m : c.clusters)
        if (m.id == id) {
            n.id = id;
            n.on = m.on;
            n.post = _spotsNodePost[ADIFString(id)].state == NSControlStateValueOn;
            m = n;
        }
    spotfeeds::setConfig(c);
    [self fillSpots];
}

// A node's Remove asks first (the base page's ask:, a sheet on the window the button is in: Settings', or Spot Configuration's while the
// section is lent to it): its spots and settings go with it (spotfeeds::setConfig drops its keys and the cluster's spots), and New QSO's
// spots go to the next node that takes them if this was the one. Removed by its id when the answer comes, from the nodes as they are then.
- (void)spotsNodeRemove:(NSButton *)sender {
    std::string id = nodeIdOf(sender);
    spotfeeds::Config c = spotfeeds::config();
    auto node = std::find_if(c.clusters.begin(), c.clusters.end(), [&](const spotfeeds::ClusterNode &n) { return n.id == id; });
    if (node == c.clusters.end()) return;
    int posting = c.postingNode();
    NSString *details = T(@"Its spots leave the Map, and its login and commands go with it.");
    if (posting == (int)(node - c.clusters.begin()))
        details = [details stringByAppendingFormat:@" %@",
                                                  T(@"New QSO then posts your spots to the next node in the list that takes them, if there is one.")];
    __weak ADIFSpotSourcesPage *weakSelf = self;
    [self ask:TF(@"Remove the node {name}?", @{@"name" : ADIFString(node->label())})
        details:details
         action:T(@"Remove")
           from:sender
           then:^{
               spotfeeds::Config now = spotfeeds::config();
               auto gone = std::remove_if(now.clusters.begin(), now.clusters.end(), [&](const spotfeeds::ClusterNode &n) { return n.id == id; });
               if (gone == now.clusters.end()) return;  // removed meanwhile
               now.clusters.erase(gone, now.clusters.end());
               spotfeeds::setConfig(now);
               [weakSelf fillSpots];
           }];
}

// ClubsOTA's Remove (shown while it was added without its account) asks first, as a node's does: it leaves the list until added again.
- (void)spotsClubsotaRemove:(id)sender {
    NSString *name = settingssearch::title(entries(), @"settings.spots", @"settings.spots.clubsota");
    __weak ADIFSpotSourcesPage *weakSelf = self;
    [self ask:TF(@"Remove the spot source {name}?", @{@"name" : name})
        details:T(@"It leaves the list until you add it again (Add…).")
         action:T(@"Remove")
           from:sender
           then:^{
               spotfeeds::Config c = spotfeeds::config();
               if (!c.clubsotaAdded) return;  // removed meanwhile
               c.clubsotaAdded = false;
               spotfeeds::setConfig(c);
               [weakSelf fillSpots];
           }];
}

#pragma mark - Add Spot Source

// A sheet of the sources that can be added; a node's form in it.

- (void)showAddSpotSource:(id)sender {
    if (_spotsAddSheet) {
        [_spotsAddSheet makeKeyAndOrderFront:nil];
        return;
    }
    NSWindow *sheet = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 560, 520)
                                                  styleMask:NSWindowStyleMaskTitled
                                                    backing:NSBackingStoreBuffered
                                                      defer:NO];
    sheet.title = T(@"Add Spot Source");
    sheet.identifier = @"settings.spots.add.window";
    sheet.releasedWhenClosed = NO;
    _spotsAddSheet = sheet;
    NSView *content = sheet.contentView;
    // The first step: the sources, as cards.
    NSTextField *title = [NSTextField labelWithString:T(@"Add Spot Source")];
    title.font = theme::title2(NSFontWeightBold);
    NSTextField *intro = wrapping(@"Choose a source to add. Spothole and PSKReporter are always in the list; switch them off there.", theme::small(),
                                  theme::faint());
    NSStackView *choices = [[NSStackView alloc] initWithFrame:NSZeroRect];
    choices.orientation = NSUserInterfaceLayoutOrientationVertical;
    choices.alignment = NSLayoutAttributeLeading;
    choices.spacing = 8;
    choices.identifier = @"settings.spots.add.list";
    __weak ADIFSpotSourcesPage *weakSelf = self;
    auto choice = ^(NSString *ident, NSString *symbol, NSString *name, NSString *line, void (^press)(void)) {
        ADIFChoiceCard *card = [[ADIFChoiceCard alloc] initWithFrame:NSZeroRect];
        card.translatesAutoresizingMaskIntoConstraints = NO;
        card.identifier = ident;
        card.onPress = press;
        card.accessibilityLabel = name;
        NSImageView *icon = [NSImageView imageViewWithImage:settingsGlyph(symbol, NSColor.labelColor, 20)];
        [icon.widthAnchor constraintEqualToConstant:28].active = YES;
        NSTextField *t = [NSTextField labelWithString:name];
        t.font = [NSFont systemFontOfSize:NSFont.systemFontSize weight:NSFontWeightSemibold];
        NSTextField *l = wrapping(line, theme::small(), theme::faint());
        NSStackView *text = [NSStackView stackViewWithViews:@[ t, l ]];
        text.orientation = NSUserInterfaceLayoutOrientationVertical;
        text.alignment = NSLayoutAttributeLeading;
        text.spacing = 2;
        NSImageView *chevron = [NSImageView imageViewWithImage:settingsGlyph(@"chevron.right", theme::faint(), 12)];
        NSStackView *row = [NSStackView stackViewWithViews:@[ icon, text, chevron ]];
        row.alignment = NSLayoutAttributeCenterY;
        row.spacing = 12;
        row.translatesAutoresizingMaskIntoConstraints = NO;
        [card addSubview:row];
        [NSLayoutConstraint activateConstraints:@[
            [row.topAnchor constraintEqualToAnchor:card.topAnchor constant:12],
            [row.bottomAnchor constraintEqualToAnchor:card.bottomAnchor constant:-12],
            [row.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:14],
            [row.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-14]
        ]];
        [choices addArrangedSubview:card];
        [card.widthAnchor constraintEqualToAnchor:choices.widthAnchor].active = YES;
    };
    choice(@"spots.add.cluster", @"network", T(@"DX Cluster Node"),
           T(@"A DX cluster node by telnet, logged in with your callsign: the spots its users and the linked nodes post, skimmer (RBN) spots "
             @"if you turn them on there, and the spots you post. Add as many as you like."),
           ^{ [weakSelf showAddNodeForm]; });
    if (!spotfeeds::config().clubsotaShown)
        choice(@"spots.add.clubsota", @"leaf", @"ClubsOTA",
               T(@"Park activation spots from clubsota.app, an independent club awards programme; no token needed. Its account (Accounts) "
                 @"adds spotting yourself."),
               ^{
                   ADIFSpotSourcesPage *me = weakSelf;
                   spotfeeds::Config c = spotfeeds::config();
                   c.clubsotaAdded = true;
                   c.clubsota = true;
                   spotfeeds::setConfig(c);
                   [me closeAddSpotSource:nil];
                   [me fillSpots];
               });
    NSButton *cancel = [NSButton buttonWithTitle:T(@"Cancel") target:self action:@selector(closeAddSpotSource:)];
    cancel.keyEquivalent = @"\e";
    cancel.identifier = @"settings.spots.add.cancel";
    NSStackView *chooser = [NSStackView stackViewWithViews:@[ title, intro, choices ]];
    chooser.orientation = NSUserInterfaceLayoutOrientationVertical;
    chooser.alignment = NSLayoutAttributeLeading;
    chooser.spacing = 10;
    chooser.identifier = @"settings.spots.add.chooser";
    for (NSView *v in @[ intro, choices ]) [v.widthAnchor constraintEqualToAnchor:chooser.widthAnchor].active = YES;
    // The second step: a node's form.
    _spotsAddForm = [[ADIFNodeForm alloc] initWithPrefix:@"settings.spots.add"];
    NSTextField *formTitle = [NSTextField labelWithString:T(@"Add DX Cluster Node")];
    formTitle.font = theme::title2(NSFontWeightBold);
    NSTextField *formIntro =
        wrapping(@"Choose a node from the list (NG3K's and DXCluster.info's, with each node's own notes) or type one, as host:port. "
                 @"It logs in with your callsign; a node that asks for a password isn't used. For skimmer (RBN) spots, "
                 @"choose a node that relays them and turn them on with its command (Insert Command).",
                 theme::small(), theme::faint());
    _spotsAddPost = [ADIFWrappingCheckbox boxWithTitle:@"New QSO may post my spots to this node" target:nil action:nil];
    _spotsAddPost.identifier = @"settings.spots.add.post";
    _spotsAddPost.state = NSControlStateValueOn;
    NSButton *back = [NSButton buttonWithTitle:T(@"Back") target:self action:@selector(addSpotSourceBack:)];
    back.identifier = @"settings.spots.add.back";
    NSButton *add = [NSButton buttonWithTitle:T(@"Add Node") target:self action:@selector(addSpotNode:)];
    add.identifier = @"settings.spots.add.save";
    add.keyEquivalent = @"\r";
    _spotsAddProblem = wrapping(@"", theme::small(), theme::error());
    _spotsAddProblem.identifier = @"settings.spots.add.problem";
    NSView *gap = [NSView new];
    [gap setContentHuggingPriority:1 forOrientation:NSLayoutConstraintOrientationHorizontal];
    NSStackView *formButtons = [NSStackView stackViewWithViews:@[ gap, back, add ]];
    formButtons.spacing = 8;
    NSStackView *form = [NSStackView stackViewWithViews:@[ formTitle, formIntro, _spotsAddForm.view, _spotsAddPost, _spotsAddProblem, formButtons ]];
    form.orientation = NSUserInterfaceLayoutOrientationVertical;
    form.alignment = NSLayoutAttributeLeading;
    form.spacing = 10;
    form.detachesHiddenViews = YES;
    form.identifier = @"settings.spots.add.form";
    for (NSView *v in @[ formIntro, _spotsAddForm.view, _spotsAddPost, _spotsAddProblem, formButtons ])
        [v.widthAnchor constraintEqualToAnchor:form.widthAnchor].active = YES;
    form.hidden = YES;
    _spotsAddChooser = chooser;
    _spotsAddFormView = form;
    // A node from the list that takes spots only with a password or a registration: its box goes off.
    _spotsAddForm.onNodeChosen = ^(bool takesSpots) { [weakSelf addPostBox].state = takesSpots ? NSControlStateValueOn : NSControlStateValueOff; };
    for (NSView *v in @[ chooser, form, cancel ]) {
        v.translatesAutoresizingMaskIntoConstraints = NO;
        [content addSubview:v];
    }
    for (NSView *v in @[ chooser, form ])
        [NSLayoutConstraint activateConstraints:@[
            [v.topAnchor constraintEqualToAnchor:content.topAnchor constant:20],
            [v.leadingAnchor constraintEqualToAnchor:content.leadingAnchor constant:22],
            [v.trailingAnchor constraintEqualToAnchor:content.trailingAnchor constant:-22],
            [v.bottomAnchor constraintLessThanOrEqualToAnchor:cancel.topAnchor constant:-12]
        ]];
    [NSLayoutConstraint activateConstraints:@[
        [cancel.trailingAnchor constraintEqualToAnchor:content.trailingAnchor constant:-22],
        [cancel.bottomAnchor constraintEqualToAnchor:content.bottomAnchor constant:-18]
    ]];
    if (!ui::sheet(sheet, self.settings.view.window, ^(NSModalResponse) { [weakSelf spotSheetEnded]; })) {
        [sheet center];
        [sheet makeKeyAndOrderFront:nil];
    }
}

- (NSButton *)addPostBox {
    return _spotsAddPost;
}

- (void)showAddNodeForm {
    spotfeeds::ClusterNode blank;
    [_spotsAddForm load:blank];
    _spotsAddPost.state = NSControlStateValueOn;
    _spotsAddProblem.stringValue = @"";
    _spotsAddChooser.hidden = YES;
    _spotsAddFormView.hidden = NO;
    [_spotsAddSheet makeFirstResponder:_spotsAddForm.nodeBox];
}

- (void)addSpotSourceBack:(id)sender {
    _spotsAddFormView.hidden = YES;
    _spotsAddChooser.hidden = NO;
}

- (void)addSpotNode:(id)sender {
    spotfeeds::ClusterNode n = [_spotsAddForm node];
    if (n.host.empty() || n.port <= 0) {
        _spotsAddProblem.stringValue = T(@"Choose a node from the list, or type its host and port (host:port).");
        return;
    }
    spotfeeds::Config c = spotfeeds::config();
    n.id = spotfeeds::newClusterId(c);
    n.on = true;
    n.post = _spotsAddPost.state == NSControlStateValueOn;
    c.clusters.push_back(n);
    spotfeeds::setConfig(c);
    [self closeAddSpotSource:nil];
    [self fillSpots];
}

- (void)closeAddSpotSource:(id)sender {
    NSWindow *sheet = _spotsAddSheet;
    if (!sheet) return;
    if (sheet.sheetParent) [sheet.sheetParent endSheet:sheet];
    else [sheet orderOut:nil];
    [self spotSheetEnded];
}

- (void)spotSheetEnded {
    _spotsAddSheet = nil;
    _spotsAddForm = nil;
}

#pragma mark - The heading of the group, and search

- (void)accountsChanged {
    if (_spotsCards) [self fillSpots];  // ClubsOTA's and HRDLog.net's spot cards follow their accounts
}

// What its group's heading says (Settings' summarize).
- (void)summarizeGroups {
    auto say = ^(NSString *ident, NSString *text) { [self say:text ofGroup:ident]; };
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
}

+ (settingssearch::Entries)searchEntries {
    // The heading and Add, then each card in the order it shows (the cards' order as dragged): its name, the line under it and what it
    // holds; a DX cluster node's by its name.
    const settingssearch::Entries &table = entries();
    std::map<std::string, settingssearch::Entries> cards;
    std::string card;
    for (size_t i = 2; i < table.size(); ++i) {
        NSString *control = table[i].control;
        for (NSString *key in @[ @"spothole", @"psk", @"clubsota", @"hrdlog" ])  // a card's own entry: its name, by its switch
            if ([control isEqualToString:[@"settings.spots." stringByAppendingString:key]]) card = ADIFStd(key);
        cards[card].push_back(table[i]);
    }
    spotfeeds::Config c = spotfeeds::config();
    for (const spotfeeds::ClusterNode &n : c.clusters)
        cards["node." + n.id] = {{@"settings.spots", [@"settings.spots.switch." stringByAppendingString:ADIFString(n.id)], ADIFString(n.label()), nil,
                                  nullptr, false}};
    settingssearch::Entries out(table.begin(), table.begin() + 2);
    for (NSString *key in spotOrder(naturalSpotKeys(c)))
        for (const settingssearch::Entry &e : cards[ADIFStd(key)])
            if (!([e.control isEqualToString:@"settings.spots.account.clubsota"] && !settingsstatus::accountUser("clubsota")) &&
                !([e.control isEqualToString:@"settings.spots.clubsota.remove"] && !(c.clubsotaAdded && !settingsstatus::accountUser("clubsota"))))
                out.push_back(e);
    return out;
}

@end
