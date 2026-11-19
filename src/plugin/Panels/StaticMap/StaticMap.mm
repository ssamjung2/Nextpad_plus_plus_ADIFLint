// The Static Map panel: see StaticMap.h.
#import "Panels/StaticMap/StaticMap.h"

#import "Foundation/L10n.h"
#import "Foundation/Observe.h"
#import "Panels/StaticMap/StaticMapView.h"
#import "Windowing/PanelHost.h"
#import "Windowing/Panels.h"
#import "Windowing/WindowHost.h"
#include "adif_layout.h"

namespace {
ADIFHostPanel *gStaticMapWindow;
ADIFStaticMapView *gStaticMapView;  // its content, kept: docked under windowing::containment(), its window has none
ADIFPanelHost *gStaticMapHost;      // with windowing::containment(): its content a view controller, shown through its host
}  // namespace

namespace {
// Its title in the language chosen (the console's retitleMenu did this, on the same notification).
void retitle() {
    if (gStaticMapHost) gStaticMapHost.title = T(@"Static Map");  // its frame's too, which a hosted window's title doesn't reach
    else if (gStaticMapWindow) gStaticMapWindow.title = T(@"Static Map");
}
}  // namespace

namespace staticmap {

void open() {
    ADIFHostPanel *window = gStaticMapWindow;
    if (!window) {
        window = windowing::makeHost(adif::layout::kContactMap, windowing::HostKind::Panel, NSMakeRect(0, 0, 360, 250),
                                     NSWindowStyleMaskTitled | NSWindowStyleMaskClosable | NSWindowStyleMaskResizable, nil, nil);
        window.contentMinSize = NSMakeSize(240, 160);
        window.title = T(@"Static Map");
        gStaticMapView = [[ADIFStaticMapView alloc] initWithFrame:NSMakeRect(0, 0, 360, 250)];
        gStaticMapHost = windowing::hostContent(window, gStaticMapView);  // with windowing::containment(): in this window or a console frame
        ui::observe(NSWindowWillCloseNotification, window, nil,  // closed (or its frame): the Map's button follows
                    ^(NSNotification *) { ADIFPanelShownChanged(); });
        ui::observe(ADIFLanguageChangedNotification, nil, nil, ^(NSNotification *) { retitle(); });
        gStaticMapWindow = window;
    }
    [gStaticMapView setNeedsDisplay:YES];
    if (gStaticMapHost) [gStaticMapHost show];
    else [window makeKeyAndOrderFront:nil];
    ADIFPanelShownChanged();
}

// Through its host with windowing::containment(); else through its window, which the console answers for while it is docked.
bool shown() {
    if (gStaticMapHost) return gStaticMapHost.shown;
    return gStaticMapWindow && gStaticMapWindow.visible;
}

void toggle() {
    if (!shown()) return open();
    if (gStaticMapHost) [gStaticMapHost hide];  // in the console: its frame closes
    else [gStaticMapWindow performClose:nil];  // docked: its frame closes
    ADIFPanelShownChanged();
}

}  // namespace staticmap
