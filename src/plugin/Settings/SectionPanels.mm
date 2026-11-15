// Settings sections as panels of their own: Spot Configuration and Your Station.
#import "Settings/SettingsWindowInternal.h"

#import <Cocoa/Cocoa.h>

#import "L10n.h"
#import "Panels.h"
#import "PluginHost.h"
#import "PluginState.h"
#import "SettingsPanel.h"
#import "ToolWindow.h"
#import "Workspace.h"
#include "adif_layout.h"


using namespace pluginstate;

// ── Settings sections as panels of their own ──

namespace pluginstate {

// Spot Sources (Settings' Spots section) and Your Station: normal windows (they have fields to
// type in) that dock, so they can be tabs in the Operating Console. Opened, the section's
// controls move into the panel; closed, they go back to Settings.
struct SectionPanel {
    const char *id;  // its panel's (adif_layout.h); its Settings group, dock item and title are in the panel table (Panels.mm)
    ADIFDockWindow *window;
};
static SectionPanel gSectionPanels[] = {
    {adif::layout::kSpotSources, nil},
    {adif::layout::kStation, nil},
};

static void openSectionPanel(SectionPanel &p) {
    ensureSettings();
    const panels::Spec &spec = *panels::find(p.id);
    if (!p.window) {
        ADIFDockWindow *w = [[ADIFDockWindow alloc] initWithContentRect:NSMakeRect(0, 0, 400, 460)
                                                              styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskClosable |
                                                                        NSWindowStyleMaskResizable | NSWindowStyleMaskMiniaturizable
                                                                backing:NSBackingStoreBuffered
                                                                  defer:YES];
        w.dockItem = spec.item;
        w.title = T(spec.title);
        w.identifier = [@"settings.panel." stringByAppendingString:@(spec.id)];
        w.releasedWhenClosed = NO;
        w.tabbingMode = NSWindowTabbingModeDisallowed;
        w.contentMinSize = NSMakeSize(320, 200);
        NSScrollView *scroll = [[NSScrollView alloc] initWithFrame:NSZeroRect];
        scroll.hasVerticalScroller = YES;
        scroll.autohidesScrollers = YES;
        scroll.drawsBackground = NO;
        scroll.documentView = [[ADIFSettingsPage alloc] initWithFrame:NSZeroRect];
        scroll.documentView.translatesAutoresizingMaskIntoConstraints = NO;
        NSClipView *clip = scroll.contentView;
        [NSLayoutConstraint activateConstraints:@[
            [scroll.documentView.leadingAnchor constraintEqualToAnchor:clip.leadingAnchor],
            [scroll.documentView.topAnchor constraintEqualToAnchor:clip.topAnchor],
            [scroll.documentView.widthAnchor constraintEqualToAnchor:clip.widthAnchor],
        ]];
        w.contentView = scroll;
        [w center];
        NSString *section = spec.section;
        [[NSNotificationCenter defaultCenter] addObserverForName:NSWindowWillCloseNotification  // closed (or its frame): the controls back in Settings
                                                          object:w
                                                           queue:nil
                                                      usingBlock:^(NSNotification *) {
                                                          [g.settings returnSection:section];
                                                          ADIFPanelShownChanged();
                                                      }];
        p.window = w;
    }
    NSView *page = ((NSScrollView *)p.window.contentView).documentView;  // docked too: the window answers with its frame's content
    if (NSView *controls = [g.settings takeSection:spec.section]; controls && controls.superview != page) {
        controls.translatesAutoresizingMaskIntoConstraints = NO;
        [page addSubview:controls];
        [NSLayoutConstraint activateConstraints:@[
            [controls.topAnchor constraintEqualToAnchor:page.topAnchor constant:kADIFMargin],
            [controls.leadingAnchor constraintEqualToAnchor:page.leadingAnchor constant:kADIFMargin],
            [controls.trailingAnchor constraintEqualToAnchor:page.trailingAnchor constant:-kADIFMargin],
            [page.bottomAnchor constraintEqualToAnchor:controls.bottomAnchor constant:kADIFMargin],
        ]];
    }
    [g.settings showSource:-1];  // its values as they are now
    [p.window makeKeyAndOrderFront:nil];
}

}  // namespace pluginstate

namespace adifhost {
bool spotSourcesShown() { return gSectionPanels[0].window && gSectionPanels[0].window.visible; }
void openSpotSources() { openSectionPanel(gSectionPanels[0]); }
void closeSpotSources() {
    if (spotSourcesShown()) [gSectionPanels[0].window performClose:nil];
}
bool stationShown() { return gSectionPanels[1].window && gSectionPanels[1].window.visible; }
void openStation() { openSectionPanel(gSectionPanels[1]); }
void closeStation() {
    if (stationShown()) [gSectionPanels[1].window performClose:nil];
}
}  // namespace adifhost
