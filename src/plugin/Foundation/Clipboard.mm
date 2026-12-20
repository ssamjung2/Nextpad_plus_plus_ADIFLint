// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The clipboard: see Clipboard.h. The general pasteboard, or the tests' own.
#import "Foundation/Clipboard.h"

#include <cstdlib>

namespace clipboard {

NSPasteboard *pasteboard() {
    const char *name = getenv("ADIFLINT_TEST_PASTEBOARD");
    return name ? [NSPasteboard pasteboardWithName:@(name)] : NSPasteboard.generalPasteboard;
}

}  // namespace clipboard
