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
ADIFQsoDetailsView *gQsoDetailsView;  // its content, kept: docked under windowing::containment(), its window has none
ADIFPanelHost *gQsoDetailsHost;       // with windowing::containment(): its content a view controller, shown through its host
}  // namespace

namespace {
// Its title in the language chosen (the console's retitleMenu did this, on the same notification).
void retitle() {
    if (gQsoDetailsHost) gQsoDetailsHost.title = T(@"QSO Details");  // its frame's too, which a hosted window's title doesn't reach
    else if (gQsoDetailsWindow) gQsoDetailsWindow.title = T(@"QSO Details");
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
        gQsoDetailsHost = windowing::hostContent(window, gQsoDetailsView);  // with windowing::containment(): in this window or a console frame
        ui::observe(NSWindowWillCloseNotification, window, nil,  // closed (or its frame): the Map's button follows
                    ^(NSNotification *) { ADIFPanelShownChanged(); });
        ui::observe(ADIFLanguageChangedNotification, nil, nil, ^(NSNotification *) { retitle(); });
        gQsoDetailsWindow = window;
    }
    [gQsoDetailsView show:currentqso::details()];
    if (gQsoDetailsHost) [gQsoDetailsHost show];
    else [window makeKeyAndOrderFront:nil];
    ADIFPanelShownChanged();
}

// Through its host with windowing::containment() (docked too, so newqso::updateQsoDetails goes on working it out there); else
// through its window, which the console answers for while it is docked.
bool shown() {
    if (gQsoDetailsHost) return gQsoDetailsHost.shown;
    return gQsoDetailsWindow && gQsoDetailsWindow.visible;
}

void toggle() {
    if (!shown()) return open();
    if (gQsoDetailsHost) [gQsoDetailsHost hide];  // in the console: its frame closes
    else [gQsoDetailsWindow performClose:nil];
    ADIFPanelShownChanged();
}

}  // namespace qsodetails
