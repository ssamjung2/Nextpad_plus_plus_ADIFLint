// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The fixture's clipboard: the run's own pasteboard, named in ADIFLINT_TEST_PASTEBOARD before the plugin loads, so every copy and
// paste the plugin makes goes there (Foundation/Clipboard.h) and never reaches the clipboard of the Mac the run is on; and the check
// that the general pasteboard was left untouched. The harness reads and seeds only its own; of the general pasteboard only the change
// count is noted at the start and checked at the end, never what it holds. The declarations are in Harness.h.

#import "Harness.h"

NSPasteboard *gClipboard;
static NSInteger gGeneralChanges;
void ownClipboard() {
    gClipboard = [NSPasteboard pasteboardWithUniqueName];
    setenv("ADIFLINT_TEST_PASTEBOARD", gClipboard.name.UTF8String, 1);
    gGeneralChanges = NSPasteboard.generalPasteboard.changeCount;
}
// At the end of the run, in every mode.
void clipboardUntouched() {
    NSInteger now = NSPasteboard.generalPasteboard.changeCount;
    CHECK(now == gGeneralChanges, "the clipboard: the general pasteboard untouched through the run (its change count %ld, at the start %ld)",
          (long)now, (long)gGeneralChanges);
    [gClipboard releaseGlobally];
}

