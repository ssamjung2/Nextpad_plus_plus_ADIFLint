#import "Tools/LogTools.h"
#import "Tools/LogToolsInternal.h"

using namespace logtools::internal;

namespace logtools {

void documentChanged() {
    summaryDocumentChanged();
    trackerDocumentChanged();
    bulkDocumentChanged();
    dupesDocumentChanged();
    cmpDocumentChanged();
    potaDocumentChanged();
}

void documentChangedLast() {
    orgDocumentChanged();
    csvOutDocumentChanged();
}

}  // namespace logtools
