// Settings' Preferences page: language, Offline Mode, a slow connection and Night Mode (its shortcuts: ShortcutsPage.mm).
#import "Settings/SettingsInternal.h"

#import "Theme.h"
#import "Night.h"
#import "L10n.h"

#import "Network.h"

using namespace settingsinternal;

@implementation ADIFSettingsPanel (PreferencesPage)

- (NSStackView *)languageSection {
    _language = [[NSPopUpButton alloc] initWithFrame:NSZeroRect pullsDown:NO];
    _language.identifier = @"settings.language.popup";
    [_language addItemWithTitle:@"-"];  // Nextpad++'s language, named in setLanguage:
    _language.lastItem.representedObject = @"";
    for (const auto &[code, name] : ADIFLanguages()) {
        [_language addItemWithTitle:@(name.c_str())];
        _language.lastItem.representedObject = @(code.c_str());
    }
    _language.target = self;
    _language.action = @selector(languageChosen:);
    NSTextField *help = wrapping(@"The language of ADIF Lint's menu, windows and messages. The translations were drafted by Claude, "
                                 @"an AI, and are waiting for review by native speakers; anything not yet translated shows in "
                                 @"English, and so does the User Guide. The menu and new messages change at once; windows ADIF "
                                 @"Lint has already shown change when Nextpad++ starts again.",
                                 NSFont.smallSystemFontSize, theme::faint());
    return sectionGroup(N(@"Language"), @"globe", @[ help, field(T(@"Language:"), _language) ], @"settings.language", YES, nil);
}

- (void)languageChosen:(id)sender {
    if (self.onLanguageChosen) self.onLanguageChosen(_language.selectedItem.representedObject ?: @"");
}

- (void)setLanguage:(NSString *)code {
    std::string host = ADIFHostLanguage(), hostName = "English";
    for (const auto &[c, name] : ADIFLanguages())
        if (c == host) hostName = name;
    [_language itemAtIndex:0].title = TF(@"Same as Nextpad++ ({language})", @{@"language" : @(hostName.c_str())});
    NSInteger at = [_language indexOfItemWithRepresentedObject:code ?: @""];
    [_language selectItemAtIndex:at < 0 ? 0 : at];
    [self summarize];
}

- (NSStackView *)offlineSection {
    _offline = [self toggleWithAction:@selector(offlineToggled:)];  // in the card's heading
    _offline.identifier = @"settings.offline.switch";
    _offline.accessibilityLabel = T(@"Work offline: make no network requests");
    NSTextField *help = wrapping(@"For off-grid operating, or to be sure nothing is sent. Callbook lookups, spots, uploads (TQSL "
                                 @"too), imports from the online services, downloads and web pages are refused while it is on; "
                                 @"everything that works on this Mac's files goes on, and Sync Activity still hears the programs on "
                                 @"this Mac.",
                                 NSFont.smallSystemFontSize, theme::faint());
    return sectionGroup(N(@"Offline Mode"), @"wifi.slash", @[ help ], @"settings.offline", YES, _offline);
}

// Slow Network Connection: the small requests operating needs, none of the heavy ones (Network.h).
- (NSStackView *)slowNetworkSection {
    _slowNetwork = [self toggleWithAction:@selector(slowNetworkToggled:)];
    _slowNetwork.identifier = @"settings.slownet.switch";
    _slowNetwork.accessibilityLabel = T(@"Slow network connection: only the requests operating needs");
    _slowNetwork.state = ADIFSlowNetwork() ? NSControlStateValueOn : NSControlStateValueOff;
    NSView *help = explained(@"For a slow or metered link (a phone's hotspot, a satellite link): callbook lookups, uploads and Sync, imports you "
                             @"ask for, and the spot list from Spothole and ClubsOTA every five minutes go on; the heavy downloads wait.",
                             @"Left out while it is on: DX cluster connections and PSKReporter's reports, Map Detail and park-outline "
                             @"downloads, space weather, and the LoTW user list's weekly update. Turn it off when you're on a faster "
                             @"connection, and they pick up where they left off.");
    return sectionGroup(N(@"Slow Network Connection"), @"tortoise", @[ help ], @"settings.slownet", YES, _slowNetwork);
}

- (void)slowNetworkToggled:(NSSwitch *)sender {
    ADIFSetSlowNetwork(sender.state == NSControlStateValueOn);
    [self summarize];
}

- (void)offlineToggled:(id)sender {
    if (self.onOfflineToggled) self.onOfflineToggled(_offline.state == NSControlStateValueOn);
    [self summarize];
}

- (void)setOffline:(BOOL)on {
    _offline.state = on ? NSControlStateValueOn : NSControlStateValueOff;
    [self summarize];
}

- (NSStackView *)nightSection {
    _night = [self toggleWithAction:@selector(nightToggled:)];
    _night.identifier = @"settings.night.switch";
    _night.state = ADIFNightMode() ? NSControlStateValueOn : NSControlStateValueOff;
    if (!_nightObserver) {
        __weak ADIFSettingsPanel *weakSelf = self;
        _nightObserver = [[NSNotificationCenter defaultCenter] addObserverForName:ADIFNightModeChangedNotification object:nil queue:nil
                                                                       usingBlock:^(NSNotification *) {
                                                                           ADIFSettingsPanel *me = weakSelf;
                                                                           if (me) me->_night.state = ADIFNightMode() ? NSControlStateValueOn : NSControlStateValueOff;
                                                                       }];
    }
    NSView *help = explained(@"Red on black, to keep your night vision: the Map in its Night palette, and every window drawn red: ADIF Lint's, "
                             @"Nextpad++'s editor and its other windows, and each one opened while it is on.",
                             @"Title bars and the menu bar are drawn by macOS, outside any app: for the whole screen, add macOS's Color Filters "
                             @"(System Settings, Accessibility, Display, Color Filters: Color Tint, red).");
    return sectionGroup(N(@"Night Mode"), @"moon.stars", @[ help ], @"settings.night", YES, _night);
}

- (void)nightToggled:(NSSwitch *)sender {
    ADIFSetNightMode(sender.state == NSControlStateValueOn);
}

@end
