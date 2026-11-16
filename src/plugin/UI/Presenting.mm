// Popovers and sheets (Presenting.h): each made and hosted as the plugin's always were.
#import "UI/Presenting.h"
#import "UI/Theme.h"

namespace ui {

NSPopover *popover(NSPopoverBehavior behaviour, NSView *content) {
    NSViewController *vc = [[NSViewController alloc] init];
    vc.view = content;
    NSPopover *pop = [[NSPopover alloc] init];
    pop.behavior = behaviour;
    pop.contentViewController = vc;
    theme::hostPopover(pop);  // its content is set: tinted now in Night Mode
    return pop;
}

bool sheet(NSWindow *sheet, NSWindow *parent, void (^handler)(NSModalResponse returnCode)) {
    theme::host(sheet);  // before it shows, so the Night sweep never takes it for one of Nextpad++'s windows
    if (!parent) return false;
    [parent beginSheet:sheet completionHandler:handler];
    return true;
}

}  // namespace ui
