// The QSO Details panel: see QsoDetails.h.
#import "Panels/QsoDetails/QsoDetails.h"

#import "Foundation/L10n.h"
#import "Foundation/Observe.h"
#import "Panels/QsoDetails/QsoDetailsView.h"
#import "Services/CurrentQso.h"
#import "Windowing/Panels.h"
#import "Windowing/WindowHost.h"
#include "adif_layout.h"

namespace {
ADIFHostPanel *gQsoDetailsWindow;
}  // namespace

namespace {
// Its title in the language chosen (the console's retitleMenu did this, on the same notification).
void retitle() {
    if (gQsoDetailsWindow) gQsoDetailsWindow.title = T(@"QSO Details");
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
        window.contentView = [[ADIFQsoDetailsView alloc] initWithFrame:NSMakeRect(0, 0, 360, 250)];
        ui::observe(NSWindowWillCloseNotification, window, nil,  // closed (or its frame): the Map's button follows
                    ^(NSNotification *) { ADIFPanelShownChanged(); });
        ui::observe(ADIFLanguageChangedNotification, nil, nil, ^(NSNotification *) { retitle(); });
        gQsoDetailsWindow = window;
    }
    [(ADIFQsoDetailsView *)window.contentView show:currentqso::details()];
    [window makeKeyAndOrderFront:nil];
    ADIFPanelShownChanged();
}

bool shown() { return gQsoDetailsWindow && gQsoDetailsWindow.visible; }

void toggle() {
    if (!shown()) return open();
    [gQsoDetailsWindow performClose:nil];
    ADIFPanelShownChanged();
}

}  // namespace qsodetails
