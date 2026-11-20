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
ADIFStaticMapView *gStaticMapView;  // its content, kept: in the console, its window has none
ADIFPanelHost *gStaticMapHost;      // its content a view controller, shown through its host
}  // namespace

namespace {
// Its title in the language chosen (the console's retitleMenu did this, on the same notification).
void retitle() {
    gStaticMapHost.title = T(@"Static Map");  // its frame's too, which its window's title doesn't reach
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
        gStaticMapHost = windowing::hostContent(window, gStaticMapView);  // in this window or a console frame
        ui::observe(NSWindowWillCloseNotification, window, nil,  // its window closed: the Map's button follows
                    ^(NSNotification *) { ADIFPanelShownChanged(); });
        ui::observe(ADIFLanguageChangedNotification, nil, nil, ^(NSNotification *) { retitle(); });
        gStaticMapWindow = window;
    }
    [gStaticMapView setNeedsDisplay:YES];
    [gStaticMapHost show];
    ADIFPanelShownChanged();
}

// Through its host (none until it is first made): its own window, or its frame in the console.
bool shown() { return gStaticMapHost.shown; }

void toggle() {
    if (!shown()) return open();
    [gStaticMapHost hide];  // in the console, its frame closes
    ADIFPanelShownChanged();
}

}  // namespace staticmap
