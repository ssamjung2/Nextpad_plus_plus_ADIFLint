#import "Tools/LogTools.h"
#import "Foundation/L10n.h"
#import "Tools/LogToolsInternal.h"

using namespace logtools::internal;

namespace logtools {

void documentChanged() {
    if (summary.w && summary.w.window.visible) summaryRefresh();
    if (tracker.w && tracker.w.window.visible) trackerRefresh();
    bulkClear(N(@"The log changed. Preview again."));
    dupesClear(N(@"The log changed. Find Duplicates again."));
    if (cmp.w && cmp.w.window.visible && cmp.ready) cmpPlan(true);
    if (pota.w && pota.w.window.visible) potaPlan();
}

void documentChangedLast() {
    if (org.w && org.w.window.visible) orgRefresh();
    if (csvOut.w && csvOut.w.window.visible) csvOutPlan();
}

}  // namespace logtools
