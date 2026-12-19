// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The log tools' documentChanged: see LogTools.h. It hands on to each tool's part (Tools/LogToolsInternal.h).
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
    orgDocumentChanged();
    csvOutDocumentChanged();
}

}  // namespace logtools
