// The clipboard (clipboard::pasteboard): the one place the plugin reaches it, for every copy and paste.
#pragma once

#import <Cocoa/Cocoa.h>

namespace clipboard {

// The general pasteboard; in the tests, the pasteboard ADIFLINT_TEST_PASTEBOARD names, so a run never reads or writes the clipboard of
// the Mac it runs on.
NSPasteboard *pasteboard();

}  // namespace clipboard
