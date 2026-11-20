// The QSO Details panel: see QsoDetails.h.
#import "Panels/QsoDetails/QsoDetails.h"

#import "Foundation/L10n.h"
#import "Foundation/Observe.h"
#import "Panels/QsoDetails/QsoDetailsView.h"
#import "Services/CurrentQso.h"
#import "Windowing/PanelHost.h"
#import "Windowing/Panels.h"
#import "Windowing/WindowHost.h"
#include "adif_layout.h"

namespace {
ADIFHostPanel *gQsoDetailsWindow;
ADIFQsoDetailsView *gQsoDetailsView;  // its content, kept: in the console, its window has none
ADIFPanelHost *gQsoDetailsHost;       // its content a view controller, shown through its host
}  // namespace

namespace {
// Its title in the language chosen (the console's retitleMenu did this, on the same notification).
void retitle() {
    gQsoDetailsHost.title = T(@"QSO Details");  // its frame's too, which its window's title doesn't reach
}
}  // namespace

namespace qsodetails {

void open() {
    ADIFHostPanel *window = gQsoDetailsWindow;
    if (!window) {
        window = windowing::makeHost(adif::layout::kQsoDetails, windowing::HostKind::Panel, NSMakeRect(0, 0, 360, 250),
                                     NSWindowStyleMaskTitled | NSWindowStyleMaskClosable | NSWindowStyleMaskResizable, nil, nil);
        window.contentMinSize = NSMakeSize(240, 160);
        window.title = T(@"QSO Details");
        gQsoDetailsView = [[ADIFQsoDetailsView alloc] initWithFrame:NSMakeRect(0, 0, 360, 250)];
        gQsoDetailsHost = windowing::hostContent(window, gQsoDetailsView);  // in this window or a console frame
        ui::observe(NSWindowWillCloseNotification, window, nil,  // its window closed: the Map's button follows
                    ^(NSNotification *) { ADIFPanelShownChanged(); });
        ui::observe(ADIFLanguageChangedNotification, nil, nil, ^(NSNotification *) { retitle(); });
        gQsoDetailsWindow = window;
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
