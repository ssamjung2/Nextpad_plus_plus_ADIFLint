// The QSO Details panel: see QsoDetails.h.
#import "Panels/QsoDetails/QsoDetails.h"

#import "Foundation/Observe.h"
#import "Panels/QsoDetails/QsoDetailsView.h"
#import "Services/CurrentQso.h"
#import "Windowing/PanelHost.h"
#import "Windowing/Panels.h"
#import "Windowing/WindowHost.h"
#include "adif_layout.h"

namespace {
ADIFQsoDetailsView *gQsoDetailsView;  // its content, kept: in the console, its window has none
ADIFPanelHost *gQsoDetailsHost;       // its content a view controller, shown through its host
}  // namespace

namespace qsodetails {

void open() {
    if (!gQsoDetailsHost) {
        NSWindow<ADIFWindowHost> *window =
            windowing::makeHost(adif::layout::kQsoDetails, windowing::HostKind::Panel, NSMakeRect(0, 0, 360, 250),
                                NSWindowStyleMaskTitled | NSWindowStyleMaskClosable | NSWindowStyleMaskResizable, nil, nil);
        window.contentMinSize = NSMakeSize(240, 160);
        gQsoDetailsView = [[ADIFQsoDetailsView alloc] initWithFrame:NSMakeRect(0, 0, 360, 250)];
        gQsoDetailsHost = windowing::hostContent(window, gQsoDetailsView);  // in this window or a console frame; titled by its entry
        ui::observe(NSWindowWillCloseNotification, window, nil,  // its window closed: the Map's button follows
                    ^(NSNotification *) { ADIFPanelShownChanged(); });
    }
    [gQsoDetailsView show:currentqso::details()];
    [gQsoDetailsHost show];
    ADIFPanelShownChanged();
}

// Through its host (none until it is first made): its own window, or its frame in the console (so newqso::updateQsoDetails goes
// on working it out there).
bool shown() { return gQsoDetailsHost.shown; }

void toggle() {
    if (!shown()) return open();
    [gQsoDetailsHost hide];  // in the console, its frame closes
    ADIFPanelShownChanged();
}

}  // namespace qsodetails
