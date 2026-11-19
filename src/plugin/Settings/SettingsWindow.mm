// The Settings window: ADIFSettingsPanel made and kept up to date, the window round it, and opening it.
#import "Settings/SettingsWindowInternal.h"

#import <Cocoa/Cocoa.h>

#import "Services/Country.h"
#import "Services/IotaGroups.h"
#import "Foundation/L10n.h"
#import "Services/LotwUsers.h"
#import "Services/MapDetail.h"
#import "Foundation/Network.h"
#import "Windowing/Panels.h"
#import "Foundation/PluginHost.h"
#import "Services/PotaParks.h"
#import "Settings/SettingsInternal.h"
#import "Settings/SettingsPanel.h"
#import "Settings/Pages/EditorPage.h"
#import "Settings/Pages/MapPage.h"
#import "Settings/Pages/PotaPage.h"
#import "Settings/Pages/PreferencesPage.h"
#import "Settings/Pages/QsoDataPage.h"
#import "Services/Station.h"
#import "UI/Theme.h"
#import "Foundation/Strings.h"
#include "adif_lint.h"

#include <array>
#include <cctype>
#include <cstdlib>
#include <string>
#include <string_view>

namespace settingswindow {

static ADIFSettingsPanel *gSettings;  // made once, by ensureSettings

ADIFSettingsPanel *panel() { return gSettings; }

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
    if (!gSettings) {
        gSettings = [[ADIFSettingsPanel alloc] init];
        gSettings.onLotwUsersUpdate = ^{
            ADIFUpdateLotwUsers(^(BOOL ok, NSString *message) { [gSettings.qsoData setLotwUsersStatus:message ok:ok]; });
        };
        gSettings.onPotaUpdate = ^{
            ADIFUpdatePotaParks(^(BOOL ok, NSString *message) {
                [gSettings.pota setPotaStatus:message ok:ok];
                if (ok) [NSNotificationCenter.defaultCenter postNotificationName:ADIFPotaParksChangedNotification object:nil];
            });
        };
        gSettings.onIotaUpdate = ^{
            ADIFUpdateIotaGroups(^(BOOL ok, NSString *message) {
                [gSettings.qsoData setIotaStatus:message ok:ok];
                if (ok) [NSNotificationCenter.defaultCenter postNotificationName:ADIFIotaGroupsChangedNotification object:nil];
            });
        };
        gSettings.onCountryUpdate = ^{
            ADIFUpdateCountryData(^(BOOL ok, NSString *message) { [gSettings.qsoData setCountryStatus:message ok:ok]; });
        };
        gSettings.onChanged = ^(NSInteger changed) { adifhost::enrichAccountChanged(changed); };
        gSettings.onStationSave = ^(NSString *callText, NSString *gridText) {
            std::string call = upperAscii(trimmed(callText.UTF8String ?: "")), grid = trimmed(gridText.UTF8String ?: "");
            if (!grid.empty() && !adif::isAdifGridSquare(grid)) {
                [gSettings setStationStatus:@"The grid is a 4, 6 or 8 character Maidenhead locator, such as EN52 or EN52wa."
                                         ok:NO];
                return;
            }
            if (grid.size() >= 2) grid = upperAscii(grid.substr(0, 4)) + grid.substr(4);
            adifhost::setSetting("stationCall", call);
            adifhost::setSetting("stationGrid", grid);
            [gSettings setStationCall:ADIFString(call) grid:ADIFString(grid) logsFolder:ADIFString(adifhost::setting("logsFolder"))];
            [gSettings setStationStatus:@"Saved." ok:YES];
        };
        gSettings.onChooseLogsFolder = ^{
            NSOpenPanel *panel = [NSOpenPanel openPanel];
            panel.canChooseDirectories = YES;
            panel.canChooseFiles = NO;
            panel.message = T(@"Choose the folder of logs that Worked Before searches");
            std::string dir;
            if (const char *test = getenv("ADIFLINT_TEST_FOLDER")) dir = test;
            else if ([panel runModal] == NSModalResponseOK) dir = panel.URL.path.UTF8String ?: "";
            if (dir.empty()) return;
            adifhost::setSetting("logsFolder", dir);
            [gSettings setStationCall:ADIFString(adifhost::setting("stationCall")) grid:ADIFString(adifhost::setting("stationGrid"))
                           logsFolder:ADIFString(dir)];
        };
        gSettings.onStationProfiles = ^{ station::cmdStationProfiles(); };
        // Spot Sources and Your Station as panels of their own (through the Panels menu's calls).
        gSettings.onShowSection = ^(NSString *ident) {
            for (const panels::Spec &s : panels::all())  // the panel that is this section (the panel table's)
                if (s.section && [ident isEqualToString:s.section]) {
                    panels::setShown(s.id, true);
                    break;
                }
        };
        [gSettings offerPanel:@"settings.spots" tip:T(@"Spot Configuration in a panel of its own, beside the spots or as a tab in the Operating Console")];
        [gSettings offerPanel:@"settings.station" tip:T(@"Your Station in a panel of its own, beside New QSO or as a tab in the Operating Console")];
        gSettings.onOfflineToggled = ^(BOOL on) { ADIFSetOffline(on); };
        gSettings.onLanguageChosen = ^(NSString *code) {
            adifhost::setSetting("uiLanguage", ADIFStd(code));
            ADIFLoadLanguage();
        };
        gSettings.onAdifVersion = ^(NSString *version) { adifhost::chooseAdifVersion(ADIFStd(version)); };
        gSettings.onMapDetailCheck = ^(NSString *choice, NSInteger zoom) {
            [gSettings.map setMapDetailState:@"Checking..." ok:YES checked:NO busy:YES];
            mapdetail::check(choice.UTF8String ?: "", (int)zoom, ^(BOOL ok, NSString *message) {
                [gSettings.map setMapDetailState:message ok:ok checked:ok busy:NO];
            });
        };
        gSettings.onMapDetailDownload = ^{
            mapdetail::download(^(NSString *message) { [gSettings.map setMapDetailState:message ok:YES checked:NO busy:YES]; },
                                ^(BOOL ok, NSString *message) {
                                    [gSettings.map setMapDetailState:message ok:ok checked:NO busy:NO];
                                    refreshMapDetail();
                                });
        };
        gSettings.onMapDetailStop = ^{
            mapdetail::stop();
            [gSettings.map setMapDetailState:@"Stopped. Nothing was kept." ok:YES checked:NO busy:NO];
        };
        gSettings.onMapDetailRemove = ^(NSString *path) {
            std::string why;
            bool ok = mapdetail::remove(path.UTF8String ?: "", &why);
            [gSettings.map setMapDetailState:ok ? @"Removed." : @(why.c_str()) ok:ok checked:NO busy:mapdetail::busy()];
            refreshMapDetail();
        };
        gSettings.onAccountsChanged = ^(BOOL lookupDefaultChanged) { adifhost::lookupAccountsChanged(lookupDefaultChanged); };
        gSettings.onEditorOption = ^(NSInteger option, BOOL on) { adifhost::setEditorOption(option, on); };
    }
    [gSettings.qsoData setCountryStatus:ADIFCountryDataStatus() ok:YES];
    [gSettings.qsoData setLotwUsersStatus:ADIFLotwUsersStatus() ok:YES];
    [gSettings.qsoData setIotaStatus:ADIFIotaGroupsStatus() ok:YES];
    [gSettings.pota setPotaStatus:ADIFPotaParksStatus() ok:YES];
    [gSettings setStationCall:ADIFString(adifhost::setting("stationCall")) grid:ADIFString(adifhost::setting("stationGrid"))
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
    ADIFSettingsDocument *page = [[ADIFSettingsDocument alloc] initWithFrame:NSZeroRect];
    page.translatesAutoresizingMaskIntoConstraints = NO;
    NSView *settings = gSettings.view;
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
    NSSearchField *searchField = gSettings.searchField;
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

}  // namespace settingswindow
