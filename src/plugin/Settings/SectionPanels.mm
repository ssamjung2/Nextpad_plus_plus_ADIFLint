// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// Section panels: Spot Configuration (Spot Sources' Spots section) and Your Station (Station & Profiles' section) as operating panels
// of their own, in a window or a console frame, holding the controls their page lends them while they are open (SettingsWindow.h
// declares the calls). Its parts: a section panel's content, and opening, asking and closing.
//
// Identifiers: settings.panel.<panel id> (each panel's window).
// See:         docs/WINDOWING_ARCHITECTURE.md, 10.1 (Spot Configuration, Your Station as panels).
#import "Settings/SettingsWindowInternal.h"

#import <Cocoa/Cocoa.h>

#import "Windowing/Panels.h"
#import "Windowing/PanelHost.h"
#import "Foundation/PluginHost.h"
#import "Settings/SettingsInternal.h"
#import "UI/Theme.h"
#import "Windowing/WindowHost.h"
#import "Foundation/Observe.h"
#include "adif_layout.h"

#pragma mark - The content of a section panel

// A section panel's content (its window's, or its console frame's while it is in the console): a scroll view with a top-aligned
// document, which the section's controls move into while the panel is open. Their page is still their target.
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

#pragma mark - Opening, asking and closing

namespace settingswindow {

// Spot Configuration (Spot Sources' Spots section) and Your Station: normal windows (they have fields to type in, and HIG keeps typing
// out of floating panels), which can also be frames of the Operating Console. Opened, the section's controls move into the panel;
// closed, they go back to Settings.
struct SectionPanel {
    const char *id;  // its panel's (adif_layout.h); its Settings group and title are in the panel table (PanelTable.mm)
    ADIFSectionPanel *content;  // its window's content view's controller
    ADIFPanelHost *host;        // its content's host, which shows, hides and asks, and has its window
};
static SectionPanel gSectionPanels[] = {
    {adif::layout::kSpotSources, nil, nil},
    {adif::layout::kStation, nil, nil},
};

static void openSectionPanel(SectionPanel &p) {
    ensureSettings();
    const panels::Spec &spec = *panels::find(p.id);
    if (!p.host) {
        NSWindow<ADIFWindowHost> *w = windowing::makeHost(spec.id, windowing::HostKind::Window, NSMakeRect(0, 0, 400, 460),
                                                          NSWindowStyleMaskTitled | NSWindowStyleMaskClosable | NSWindowStyleMaskResizable |
                                                              NSWindowStyleMaskMiniaturizable,
                                                          nil, [@"settings.panel." stringByAppendingString:@(spec.id)]);
        w.tabbingMode = NSWindowTabbingModeDisallowed;
        ADIFSectionPanel *content = [[ADIFSectionPanel alloc] initWithNibName:nil bundle:nil];
        ADIFPanelHost *host = windowing::hostContent(w, content);  // in this window or a console frame; titled by its entry
        NSString *section = spec.section;
        ui::observe(ADIFPanelClosedNotification, host, nil, ^(NSNotification *) {  // closed (its window, or its frame): the controls back in Settings
            [[settings() pageWithGroup:section] returnSection:section];
        });
        p.content = content;
        p.host = host;
    }
    NSView *page = p.content.document;  // in the console too: its frame shows this same view
    if (NSView *controls = [[settings() pageWithGroup:spec.section] takeSection:spec.section]; controls && controls.superview != page) {
        controls.translatesAutoresizingMaskIntoConstraints = NO;
        [page addSubview:controls];
        [NSLayoutConstraint activateConstraints:@[
            [controls.topAnchor constraintEqualToAnchor:page.topAnchor constant:theme::kMargin],
            [controls.leadingAnchor constraintEqualToAnchor:page.leadingAnchor constant:theme::kMargin],
            [controls.trailingAnchor constraintEqualToAnchor:page.trailingAnchor constant:-theme::kMargin],
            [page.bottomAnchor constraintEqualToAnchor:controls.bottomAnchor constant:theme::kMargin],
        ]];
    }
    [settings() showSource:-1];  // its values as they are now
    [p.host show];
}

// Through its host (none until it is first made): its own window, or its frame in the console.
static bool sectionPanelShown(const SectionPanel &p) { return p.host.shown; }
static void closeSectionPanel(const SectionPanel &p) {
    if (sectionPanelShown(p)) [p.host hide];  // in the console, its frame closes
}

bool spotSourcesShown() { return sectionPanelShown(gSectionPanels[0]); }
void openSpotSources() { openSectionPanel(gSectionPanels[0]); }
void closeSpotSources() { closeSectionPanel(gSectionPanels[0]); }
bool stationShown() { return sectionPanelShown(gSectionPanels[1]); }
void openStation() { openSectionPanel(gSectionPanels[1]); }
void closeStation() { closeSectionPanel(gSectionPanels[1]); }

}  // namespace settingswindow
