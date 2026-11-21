// SPDX-License-Identifier: GPL-3.0-or-later

// The run's own pasteboard, so the plugin's copies and pastes never reach the clipboard of the Mac the run is on, and the check that
// the general pasteboard was left untouched (its change count only: what it holds is never read).

#import "Harness.h"

// The clipboard: the run's own pasteboard, named in ADIFLINT_TEST_PASTEBOARD before the plugin loads, so every copy and paste the plugin
// makes goes there (Foundation/Clipboard.h), and the harness reads and seeds only that one. The general pasteboard, the clipboard of the
// Mac the run is on, is never read or written: only its change count (not what it holds) is noted at the start and checked at the end.
NSPasteboard *gClipboard;
static NSInteger gGeneralChanges;
void ownClipboard() {
    gClipboard = [NSPasteboard pasteboardWithUniqueName];
    setenv("ADIFLINT_TEST_PASTEBOARD", gClipboard.name.UTF8String, 1);
    gGeneralChanges = NSPasteboard.generalPasteboard.changeCount;
}
// At the end of the run, in every mode (a copy made in another app while the run goes on changes the count too).
void clipboardUntouched() {
    NSInteger now = NSPasteboard.generalPasteboard.changeCount;
    CHECK(now == gGeneralChanges, "the clipboard: the general pasteboard untouched through the run (its change count %ld, at the start %ld)", (long)now,
          (long)gGeneralChanges);
    [gClipboard releaseGlobally];
}

