// The Settings window: ADIFSettingsPanel made and kept up to date, the window round it, and opening it.
#import "Settings/SettingsWindowInternal.h"

#import <Cocoa/Cocoa.h>

#import "Services/Country.h"
#import "Tools/EnrichPanel.h"
#import "Services/IotaGroups.h"
#import "Foundation/L10n.h"
#import "Services/LotwUsers.h"
#import "Services/MapDetail.h"
#import "Foundation/Network.h"
#import "Windowing/Panels.h"
#import "Foundation/PluginHost.h"
#import "PluginState.h"
#import "Services/PotaParks.h"
#import "Settings/SettingsPanel.h"
#import "Services/Station.h"
#import "UI/Theme.h"
#import "Foundation/Strings.h"
#include "adif_lint.h"

#include <cctype>
#include <cstdlib>
#include <string>
#include <string_view>

namespace pluginstate {

static std::string upperAscii(std::string s) {
    for (char &c : s) c = (char)std::toupper((unsigned char)c);
    return s;
}

static std::string trimmed(std::string_view s) {
    size_t b = s.find_first_not_of(" \t\r\n"), e = s.find_last_not_of(" \t\r\n");
    return b == std::string_view::npos ? std::string() : std::string(s.substr(b, e - b + 1));
}

// ADIF Lint Settings: made once, for the Map's Settings card, with what they say now.
void ensureSettings() {
    if (!g.settings) {
        g.settings = [[ADIFSettingsPanel alloc] init];
        g.settings.onLotwUsersUpdate = ^{
            ADIFUpdateLotwUsers(^(BOOL ok, NSString *message) { [g.settings setLotwUsersStatus:message ok:ok]; });
        };
        g.settings.onPotaUpdate = ^{
            ADIFUpdatePotaParks(^(BOOL ok, NSString *message) {
                [g.settings setPotaStatus:message ok:ok];
                if (ok) [NSNotificationCenter.defaultCenter postNotificationName:ADIFPotaParksChangedNotification object:nil];
            });
        };
        g.settings.onIotaUpdate = ^{
            ADIFUpdateIotaGroups(^(BOOL ok, NSString *message) {
                [g.settings setIotaStatus:message ok:ok];
                if (ok) [NSNotificationCenter.defaultCenter postNotificationName:ADIFIotaGroupsChangedNotification object:nil];
            });
        };
        g.settings.onCountryUpdate = ^{
            ADIFUpdateCountryData(^(BOOL ok, NSString *message) { [g.settings setCountryStatus:message ok:ok]; });
        };
        g.settings.onChanged = ^(NSInteger changed) {
            // New credentials: sign in again on the next lookup.
            if (g.enrich.panel && g.enrich.panel.source == changed && !g.enrich.running) g.enrich.client = nil;
            if (g.enrich.panel) enrichUpdateAccount();
        };
        g.settings.onStationSave = ^(NSString *callText, NSString *gridText) {
            std::string call = upperAscii(trimmed(callText.UTF8String ?: "")), grid = trimmed(gridText.UTF8String ?: "");
            if (!grid.empty() && !adif::isAdifGridSquare(grid)) {
                [g.settings setStationStatus:@"The grid is a 4, 6 or 8 character Maidenhead locator, such as EN52 or EN52wa."
                                          ok:NO];
                return;
            }
            if (grid.size() >= 2) grid = upperAscii(grid.substr(0, 4)) + grid.substr(4);
            adifhost::setSetting("stationCall", call);
            adifhost::setSetting("stationGrid", grid);
            [g.settings setStationCall:ADIFString(call) grid:ADIFString(grid) logsFolder:ADIFString(adifhost::setting("logsFolder"))];
            [g.settings setStationStatus:@"Saved." ok:YES];
        };
        g.settings.onChooseLogsFolder = ^{
            NSOpenPanel *panel = [NSOpenPanel openPanel];
            panel.canChooseDirectories = YES;
            panel.canChooseFiles = NO;
            panel.message = T(@"Choose the folder of logs that Worked Before searches");
            std::string dir;
            if (const char *test = getenv("ADIFLINT_TEST_FOLDER")) dir = test;
            else if ([panel runModal] == NSModalResponseOK) dir = panel.URL.path.UTF8String ?: "";
            if (dir.empty()) return;
            adifhost::setSetting("logsFolder", dir);
            [g.settings setStationCall:ADIFString(adifhost::setting("stationCall")) grid:ADIFString(adifhost::setting("stationGrid"))
                            logsFolder:ADIFString(dir)];
        };
        g.settings.onStationProfiles = ^{ station::cmdStationProfiles(); };
        // Spot Sources and Your Station as panels of their own (through the Panels menu's calls).
        g.settings.onShowSection = ^(NSString *ident) {
            for (const panels::Spec &s : panels::all())  // the panel that is this section (the panel table's)
                if (s.section && [ident isEqualToString:s.section]) {
                    panels::setShown(s.id, true);
                    break;
                }
        };
        [g.settings offerPanel:@"settings.spots" tip:T(@"Spot Configuration in a panel of its own, beside the spots or as a tab in the Operating Console")];
        [g.settings offerPanel:@"settings.station" tip:T(@"Your Station in a panel of its own, beside New QSO or as a tab in the Operating Console")];
        g.settings.onOfflineToggled = ^(BOOL on) { ADIFSetOffline(on); };
        g.settings.onLanguageChosen = ^(NSString *code) {
            adifhost::setSetting("uiLanguage", ADIFStd(code));
            ADIFLoadLanguage();
        };
        g.settings.onAdifVersion = ^(NSString *version) { adifhost::chooseAdifVersion(ADIFStd(version)); };
        g.settings.onMapDetailCheck = ^(NSString *choice, NSInteger zoom) {
            [g.settings setMapDetailState:@"Checking..." ok:YES checked:NO busy:YES];
            mapdetail::check(choice.UTF8String ?: "", (int)zoom, ^(BOOL ok, NSString *message) {
                [g.settings setMapDetailState:message ok:ok checked:ok busy:NO];
            });
        };
        g.settings.onMapDetailDownload = ^{
            mapdetail::download(^(NSString *message) { [g.settings setMapDetailState:message ok:YES checked:NO busy:YES]; },
                                ^(BOOL ok, NSString *message) {
                                    [g.settings setMapDetailState:message ok:ok checked:NO busy:NO];
                                    refreshMapDetail();
                                });
        };
        g.settings.onMapDetailStop = ^{
            mapdetail::stop();
            [g.settings setMapDetailState:@"Stopped. Nothing was kept." ok:YES checked:NO busy:NO];
        };
        g.settings.onMapDetailRemove = ^(NSString *path) {
            std::string why;
            bool ok = mapdetail::remove(path.UTF8String ?: "", &why);
            [g.settings setMapDetailState:ok ? @"Removed." : @(why.c_str()) ok:ok checked:NO busy:mapdetail::busy()];
            refreshMapDetail();
        };
        g.settings.onAccountsChanged = ^(BOOL lookupDefaultChanged) { refreshLookupAccounts(lookupDefaultChanged); };
        g.settings.onEditorOption = ^(NSInteger option, BOOL on) {
            switch (option) {
                case 0: setAutoValidate(on); break;
                case 1: setColour(on); break;
                case 2: setAutocomplete(on); break;
                case 3: setCountCharacters(on); break;
                case 4: setCheckAdx(on); break;
                case 5: setCheckLogOnOpen(on); break;
                case 6:  // the Record Panel: shown or hidden, as its command does
                    if (on != panelVisible()) cmdRecordPanel();
                    break;
                default: break;
            }
        };
    }
    [g.settings setCountryStatus:ADIFCountryDataStatus() ok:YES];
    [g.settings setLotwUsersStatus:ADIFLotwUsersStatus() ok:YES];
    [g.settings setIotaStatus:ADIFIotaGroupsStatus() ok:YES];
    [g.settings setPotaStatus:ADIFPotaParksStatus() ok:YES];
    [g.settings setStationCall:ADIFString(adifhost::setting("stationCall")) grid:ADIFString(adifhost::setting("stationGrid"))
                    logsFolder:ADIFString(adifhost::setting("logsFolder"))];
    refreshSettingsOptions();
    [g.settings setOffline:ADIFOffline()];
    [g.settings setLanguage:ADIFString(adifhost::setting("uiLanguage"))];
    [g.settings setAdifVersion:ADIFString(adifhost::setting("adifVersion"))];
    refreshMapDetail();
}

}  // namespace pluginstate

// Settings: the Map's Settings card, with that source's group open (-1 none in particular).
// Settings' window host and dockable sections use simple top-aligned documents.
@implementation ADIFSettingsPage
- (BOOL)isFlipped { return YES; }
@end

namespace pluginstate {

NSWindow *settingsWindow() {
    static NSWindow *w;
    if (w) return w;
    ensureSettings();
    w = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 720, 700)
                                    styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskClosable | NSWindowStyleMaskMiniaturizable | NSWindowStyleMaskResizable
                                      backing:NSBackingStoreBuffered
                                        defer:NO];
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
    ADIFSettingsPage *page = [[ADIFSettingsPage alloc] initWithFrame:NSZeroRect];
    page.translatesAutoresizingMaskIntoConstraints = NO;
    NSView *settings = g.settings.view;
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
    NSSearchField *searchField = g.settings.searchField;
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

void openSettings(NSInteger source) {
    if (source == -4 && adifhost::spotSourcesShown()) return adifhost::openSpotSources();  // the Spots section is in its own panel
    NSWindow *w = settingsWindow();
    [w makeKeyAndOrderFront:nil];
    [g.settings showSource:source];
}

void refreshSettingsOptions() {
    [g.settings setEditorValidate:adifhost::options().autoValidate
                           colour:adifhost::options().colour
                     autocomplete:adifhost::options().autocomplete
                       characters:adifhost::options().countCharacters];
    [g.settings setAdxCheck:adifhost::options().checkAdx];
    [g.settings setCheckLogOnOpen:adifhost::options().checkLogOnOpen];
    [g.settings setRecordPanel:panelVisible()];
}

}  // namespace pluginstate
