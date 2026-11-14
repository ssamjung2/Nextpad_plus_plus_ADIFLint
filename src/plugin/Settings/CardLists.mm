// Settings' card lists (Accounts, Spot Sources, Applications): filling them, dragging a card into place, an account card's actions.
#import "Settings/SettingsInternal.h"

#import "L10n.h"

#import "Spots.h"

#import "ToolWindow.h"

using namespace settingsinternal;

@implementation ADIFSettingsPanel (CardLists)

// ── The lists ──

// The accounts' cards, in order; a card is made for an account the first time it is listed.
- (void)rebuildAccounts {
    if (!_accountList || _dragCard) return;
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
    if (_spotsCards) [self fillSpots];  // ClubsOTA's and HRDLog.net's spot cards follow their accounts
}

- (void)fillList:(NSStackView *)list scope:(Scope)scope {
    if (!list) return;
    NSMutableArray<ADIFAccountCard *> *wanted = [NSMutableArray array];
    for (const ai::Account &a : integrations::listed(scope)) {
        const Integration *in = integrations::find(a.integration);
        if (!in) continue;
        NSString *label = ADIFString(a.label), *key = accountKey(a.integration, label);
        ADIFAccountCard *card = _accountCards[key];
        if (!card) {
            card = [[ADIFAccountCard alloc] initWithIntegration:in label:label isNew:NO inSheet:NO owner:self];
            card.identifier = accountIdentifier(a.integration, label);
            _accountCards[key] = card;
        }
        [card refreshFromStore];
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
        BOOL uses = !found && (integrations::capabilities(in) & ai::kCallbookLookup) && integrations::usable(account);
        found |= uses;
        if (card.lookup != uses) {
            card.lookup = uses;
            [card refreshFromStore];
        }
    }
}

- (NSStackView *)listForCard:(NSView *)card {
    if ([card.identifier hasPrefix:@"settings.db."] || [card.identifier hasPrefix:@"settings.sync."]) return nil;  // not dragged
    if (card.superview == _appsCards) return _appsCards;
    return [card isKindOfClass:ADIFAccountCard.class] ? _accountList : _spotsCards;
}

// ── Dragging a card into place (Accounts and Spot Sources) ──

- (void)accountCard:(ADIFAccountCard *)card beginDragAt:(NSPoint)point {
    if (!card.isNew) [self beginDragOf:card at:point];
}
- (void)accountCard:(ADIFAccountCard *)card dragTo:(NSPoint)point event:(NSEvent *)event {
    [self dragOf:card to:point event:event];
}
- (void)accountCardEndDrag:(ADIFAccountCard *)card {
    [self endDragOf:card];
}
- (void)accountCard:(ADIFAccountCard *)card movedBy:(NSInteger)steps {
    if (!card.isNew) [self moveCard:card by:steps];
}

// The order changed while dragging: the pills that follow the order (Used for lookup, Used for spotting) follow it.
- (void)orderChangedIn:(NSStackView *)list {
    if (list == _accountList) [self refreshLookupPills];
    else if (list == _appsCards) return;  // kept when dropped
    else [self refreshSpotPostingPills];
}

// A card was dropped or moved: its list's order is kept.
- (void)cardDropped:(NSView *)card {
    if ([card isKindOfClass:ADIFAccountCard.class]) [self accountCardDropped:(ADIFAccountCard *)card];
    else if (card.superview == _appsCards) [self appCardsReordered];
    else [self spotCardsReordered];
}

// Picked up: the card is drawn lifted above the list, following the pointer, and its place in the list is a gap.
- (void)beginDragOf:(NSView<ADIFDraggableCard> *)card at:(NSPoint)point {
    if (_dragCard) [self endDragOf:_dragCard];  // one left unfinished (its release never came): dropped where it is
    NSStackView *list = [self listForCard:card];
    if (!list || list.arrangedSubviews.count < 2 || [list.arrangedSubviews indexOfObject:card] == NSNotFound) return;
    _dragCard = card;
    _dragWasExpanded = card.expanded;
    if (card.expanded) [card setExpanded:NO];  // lifted closed, its heading under the pointer
    [list layoutSubtreeIfNeeded];
    NSRect frame = card.frame;
    NSImage *picture = nil;
    if (NSBitmapImageRep *rep = [card bitmapImageRepForCachingDisplayInRect:card.bounds]) {
        [card cacheDisplayInRect:card.bounds toBitmapImageRep:rep];
        picture = [[NSImage alloc] initWithSize:card.bounds.size];
        [picture addRepresentation:rep];
    }
    ADIFDragGhost *ghost = [[ADIFDragGhost alloc] initWithFrame:frame image:picture];
    [list addSubview:ghost positioned:NSWindowAbove relativeTo:nil];
    _dragGhost = ghost;
    _dragGrab = NSMakePoint(point.x - NSMinX(frame), MAX(0, MIN(NSHeight(frame), point.y - NSMinY(frame))));
    card.placeholder = YES;
    [NSCursor.closedHandCursor push];
    animate(list, 0.12, ^{ ghost.frame = NSInsetRect(frame, -3, -2); }, nil);
}

// The pointer moved: the picture follows it up and down, the list scrolls at its edges, and the cards make room where it
// would drop.
- (void)dragOf:(NSView<ADIFDraggableCard> *)card to:(NSPoint)point event:(NSEvent *)event {
    if (card != _dragCard) return;
    NSStackView *list = [self listForCard:card];
    if (event && [_settingsScroll.contentView autoscroll:event]) point = [list convertPoint:event.locationInWindow fromView:nil];
    NSRect f = _dragGhost.frame;
    f.origin.y = MAX(-NSHeight(f) / 2, MIN(NSHeight(list.bounds) - NSHeight(f) / 2, point.y - _dragGrab.y));
    _dragGhost.frame = f;
    CGFloat middle = NSMidY(f);
    NSInteger index = 0;
    for (NSView *v in list.arrangedSubviews) {
        if (v == card) continue;
        CGFloat m = NSMidY(v.frame);
        if (list.isFlipped ? m < middle : m > middle) ++index;
    }
    NSInteger from = (NSInteger)[list.arrangedSubviews indexOfObject:card];
    if (from == NSNotFound || from == index) return;
    animate(list, 0.18,
            ^{
                [list removeArrangedSubview:card];
                [list insertArrangedSubview:card atIndex:MIN(index, (NSInteger)list.arrangedSubviews.count)];
                [list layoutSubtreeIfNeeded];
            },
            nil);
    [list addSubview:_dragGhost positioned:NSWindowAbove relativeTo:nil];  // still above the cards
    [self orderChangedIn:list];
}

// Dropped: the picture settles into the gap, the card shows again, and the order is kept.
- (void)endDragOf:(NSView<ADIFDraggableCard> *)card {
    if (card != _dragCard) return;
    [NSCursor pop];
    ADIFDragGhost *ghost = _dragGhost;
    BOOL reopen = _dragWasExpanded;
    _dragCard = nil;
    _dragGhost = nil;
    NSStackView *list = [self listForCard:card];
    [list layoutSubtreeIfNeeded];
    NSRect target = card.frame;
    animate(list, 0.15, ^{ ghost.frame = target; },
            ^{
                [ghost removeFromSuperview];
                card.placeholder = NO;
                if (reopen) [card setExpanded:YES];
            });
    [self cardDropped:card];
}

// The heading's menu (and VoiceOver's actions): a step up or down, or to the top.
- (void)moveCard:(NSView<ADIFDraggableCard> *)card by:(NSInteger)steps {
    NSStackView *list = [self listForCard:card];
    NSInteger from = (NSInteger)[list.arrangedSubviews indexOfObject:card];
    if (from == NSNotFound || _dragCard) return;
    NSInteger to = MAX(0, MIN((NSInteger)list.arrangedSubviews.count - 1, from + steps));
    if (to == from) return;
    animate(list, 0.18,
            ^{
                [list removeArrangedSubview:card];
                [list insertArrangedSubview:card atIndex:to];
                [list layoutSubtreeIfNeeded];
            },
            nil);
    [self cardDropped:card];
}

// The order on screen is kept (the accounts not on this page keep theirs, after them).
- (void)accountCardDropped:(ADIFAccountCard *)card {
    std::string before = lookupKey();
    std::vector<std::pair<std::string, std::string>> shown;
    for (NSView *v in _accountList.arrangedSubviews)
        if ([v isKindOfClass:ADIFAccountCard.class]) shown.emplace_back(((ADIFAccountCard *)v).integrationId, ADIFStd(((ADIFAccountCard *)v).label));
    integrations::setOrder(shown);
    [self refreshLookupPills];
    [self summarize];
    if (self.onAccountsChanged) self.onAccountsChanged(lookupKey() != before);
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
    if (card.isNew && in.manyAccounts() && !label.length && integrations::savedSecret(in, nil).length && !integrations::testing(in, nil))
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
        return;
    }
    std::string before = lookupKey();
    NSString *saveError = nil;
    if (!integrations::saveCredential(in, user, secret, storeLabel, &saveError)) {
        card.state = ADIFAccountSaveFailed;
        card.note = saveError ?: T(@"Could not save.");
        [card refreshFromStore];
        return;
    }
    if (card.isNew) {
        integrations::added(in.id, storeLabel);
        [self closeAddSheet:nil];
        [self rebuildAccounts];
        ADIFAccountCard *saved = _accountCards[accountKey(in.id, storeLabel)];
        saved.state = card.state == ADIFAccountSignedIn ? ADIFAccountSignedIn : ADIFAccountSaved;
        saved.note = card.note;
        [saved refreshFromStore];
        [self openGroup:@"settings.accounts"];
        [_settingsScroll layoutSubtreeIfNeeded];
        [saved scrollRectToVisible:saved.bounds];
    } else {
        card.state = ADIFAccountSaved;
        card.note = @"";
        [card reloadFields];  // the password typed is not kept in the window
        [self rebuildAccounts];
    }
    [self summarize];
    if (self.onChanged) self.onChanged(in.legacySource);
    if (self.onAccountsChanged) self.onAccountsChanged(lookupKey() != before);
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
    __weak ADIFSettingsPanel *weakSelf = self;
    integrations::testCredential(in, storeLabel, user, secret, ^(BOOL ok, NSString *message) {
        ADIFAccountCard *c = weakCard;
        ADIFSettingsPanel *panel = weakSelf;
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
        [panel summarize];
    });
}

// Remove: the account's credential is deleted, and it leaves the list (and Look up moves on to the next callbook).
- (void)accountCardRemove:(ADIFAccountCard *)card {
    const Integration &in = *card.integration;
    std::string before = lookupKey();
    integrations::remove(in.id, card.storeLabel);
    [self rebuildAccounts];
    [self summarize];
    if (self.onChanged) self.onChanged(in.legacySource);
    if (self.onAccountsChanged) self.onAccountsChanged(lookupKey() != before);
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
    if (self.onChanged) self.onChanged(card.integration->legacySource);
    if (self.onAccountsChanged) self.onAccountsChanged(lookupKey() != before);
}

@end
