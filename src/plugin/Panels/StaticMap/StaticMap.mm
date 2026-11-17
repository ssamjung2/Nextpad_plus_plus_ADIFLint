// The Static Map panel: see StaticMap.h.
#import "Panels/StaticMap/StaticMap.h"

#import "Foundation/L10n.h"
#import "Foundation/Observe.h"
#import "Panels/StaticMap/StaticMapView.h"
#import "Windowing/Panels.h"
#import "Windowing/WindowHost.h"
#include "adif_layout.h"

namespace {
ADIFHostPanel *gStaticMapWindow;
}  // namespace

namespace {
// Its title in the language chosen (the console's retitleMenu did this, on the same notification).
void retitle() {
    if (gStaticMapWindow) gStaticMapWindow.title = T(@"Static Map");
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
        window.contentView = [[ADIFStaticMapView alloc] initWithFrame:NSMakeRect(0, 0, 360, 250)];
        ui::observe(NSWindowWillCloseNotification, window, nil,  // closed (or its frame): the Map's button follows
                    ^(NSNotification *) { ADIFPanelShownChanged(); });
        ui::observe(ADIFLanguageChangedNotification, nil, nil, ^(NSNotification *) { retitle(); });
        gStaticMapWindow = window;
    }
    [window.contentView setNeedsDisplay:YES];
    [window makeKeyAndOrderFront:nil];
    ADIFPanelShownChanged();
}

bool shown() { return gStaticMapWindow && gStaticMapWindow.visible; }

void toggle() {
    if (!shown()) return open();
    [gStaticMapWindow performClose:nil];  // docked: its frame closes
    ADIFPanelShownChanged();
}

}  // namespace staticmap
