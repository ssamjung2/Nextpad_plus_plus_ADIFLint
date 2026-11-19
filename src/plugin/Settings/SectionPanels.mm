// Settings sections as panels of their own: Spot Configuration and Your Station.
#import "Settings/SettingsWindowInternal.h"

#import <Cocoa/Cocoa.h>

#import "Foundation/L10n.h"
#import "Windowing/Panels.h"
#import "Windowing/PanelHost.h"
#import "Foundation/PluginHost.h"
#import "Settings/SettingsInternal.h"
#import "UI/Theme.h"
#import "Windowing/WindowHost.h"
#import "Foundation/Observe.h"
#include "adif_layout.h"


// ── Settings sections as panels of their own ──

// A section panel's content (its window's, or its console frame's while docked): a scroll view with a top-aligned document,
// which the section's controls move into while the panel is open. Their page is still their target.
@interface ADIFSectionPanel : NSViewController
@property(nonatomic, readonly) NSView *document;  // where the section's controls go
@end

@implementation ADIFSectionPanel

- (void)loadView {
    NSScrollView *scroll = [[NSScrollView alloc] initWithFrame:NSZeroRect];
    scroll.hasVerticalScroller = YES;
    scroll.autohidesScrollers = YES;
    scroll.drawsBackground = NO;
    scroll.documentView = [[ADIFSettingsDocument alloc] initWithFrame:NSZeroRect];
    scroll.documentView.translatesAutoresizingMaskIntoConstraints = NO;
    NSClipView *clip = scroll.contentView;
    [NSLayoutConstraint activateConstraints:@[
        [scroll.documentView.leadingAnchor constraintEqualToAnchor:clip.leadingAnchor],
        [scroll.documentView.topAnchor constraintEqualToAnchor:clip.topAnchor],
        [scroll.documentView.widthAnchor constraintEqualToAnchor:clip.widthAnchor],
    ]];
    self.view = scroll;
}

- (NSView *)document {
    return ((NSScrollView *)self.view).documentView;
}

@end

namespace settingswindow {

// Spot Sources (Settings' Spots section) and Your Station: normal windows (they have fields to
// type in) that dock, so they can be tabs in the Operating Console. Opened, the section's
// controls move into the panel; closed, they go back to Settings.
struct SectionPanel {
    const char *id;  // its panel's (adif_layout.h); its Settings group, dock item and title are in the panel table (Panels.mm)
    ADIFHostWindow *window;
    ADIFSectionPanel *content;  // the window's content view's controller
    ADIFPanelHost *host;        // with windowing::containment(): its content's host, which shows, hides and asks; else nil
};
static SectionPanel gSectionPanels[] = {
    {adif::layout::kSpotSources, nil, nil, nil},
    {adif::layout::kStation, nil, nil, nil},
};

static void openSectionPanel(SectionPanel &p) {
    ensureSettings();
    const panels::Spec &spec = *panels::find(p.id);
    if (!p.window) {
        ADIFHostWindow *w = windowing::makeHost(spec.id, windowing::HostKind::Window, NSMakeRect(0, 0, 400, 460),
                                                NSWindowStyleMaskTitled | NSWindowStyleMaskClosable | NSWindowStyleMaskResizable |
                                                    NSWindowStyleMaskMiniaturizable,
                                                T(spec.title), [@"settings.panel." stringByAppendingString:@(spec.id)]);
        w.tabbingMode = NSWindowTabbingModeDisallowed;
        w.contentMinSize = NSMakeSize(320, 200);
        ADIFSectionPanel *content = [[ADIFSectionPanel alloc] initWithNibName:nil bundle:nil];
        ADIFPanelHost *host = windowing::hostContent(w, content);  // with windowing::containment(): in this window or a console frame
        [w center];
        NSString *section = spec.section;
        void (^closed)(NSNotification *) = ^(NSNotification *) {  // closed (or its frame): the controls back in Settings
            [[settings() pageWithGroup:section] returnSection:section];
            ADIFPanelShownChanged();
        };
        ui::observe(NSWindowWillCloseNotification, w, nil, closed);
        if (host) ui::observe(ADIFPanelClosedInConsoleNotification, host, nil, closed);  // its frame's closing, which its window doesn't post
        p.window = w;
        p.content = content;
        p.host = host;
    }
    NSView *page = p.content.document;  // docked too: its frame shows this same view
    if (NSView *controls = [[settings() pageWithGroup:spec.section] takeSection:spec.section]; controls && controls.superview != page) {
        controls.translatesAutoresizingMaskIntoConstraints = NO;
        [page addSubview:controls];
        [NSLayoutConstraint activateConstraints:@[
            [controls.topAnchor constraintEqualToAnchor:page.topAnchor constant:kADIFMargin],
            [controls.leadingAnchor constraintEqualToAnchor:page.leadingAnchor constant:kADIFMargin],
            [controls.trailingAnchor constraintEqualToAnchor:page.trailingAnchor constant:-kADIFMargin],
            [page.bottomAnchor constraintEqualToAnchor:controls.bottomAnchor constant:kADIFMargin],
        ]];
    }
    [settings() showSource:-1];  // its values as they are now
    if (p.host) [p.host show];
    else [p.window makeKeyAndOrderFront:nil];
}

// Through its host with windowing::containment(); else through its window, which the console answers for while it is docked.
static bool sectionPanelShown(const SectionPanel &p) {
    if (p.host) return p.host.shown;
    return p.window && p.window.visible;
}
static void closeSectionPanel(const SectionPanel &p) {
    if (!sectionPanelShown(p)) return;
    if (p.host) [p.host hide];  // in the console: its frame closes
    else [p.window performClose:nil];
}

bool spotSourcesShown() { return sectionPanelShown(gSectionPanels[0]); }
void openSpotSources() { openSectionPanel(gSectionPanels[0]); }
void closeSpotSources() { closeSectionPanel(gSectionPanels[0]); }
bool stationShown() { return sectionPanelShown(gSectionPanels[1]); }
void openStation() { openSectionPanel(gSectionPanels[1]); }
void closeStation() { closeSectionPanel(gSectionPanels[1]); }

}  // namespace settingswindow
