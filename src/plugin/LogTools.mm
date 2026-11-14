#import "LogTools.h"
#import "L10n.h"
#import "ToolWindow.h"
#import "Tools/LogToolsInternal.h"

using namespace logtools::internal;

namespace logtools {

void documentChanged() {
    static int64_t token = 0;
    int64_t mine = ++token;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.25 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if (mine != token) return;
        if (tableVisible()) tableRefresh();
        if (summary.w && summary.w.window.visible) summaryRefresh();
        if (tracker.w && tracker.w.window.visible) trackerRefresh();
        bulkClear(N(@"The log changed. Preview again."));
        dupesClear(N(@"The log changed. Find Duplicates again."));
        if (cmp.w && cmp.w.window.visible && cmp.ready) cmpPlan(true);
        if (pota.w && pota.w.window.visible) potaPlan();
        if (spots.w && spots.w.window.visible && !spots.all.empty()) spotsShow();
        if (org.w && org.w.window.visible) orgRefresh();
        if (csvOut.w && csvOut.w.window.visible) csvOutPlan();
    });
}

void bufferActivated() { documentChanged(); }

}  // namespace logtools
