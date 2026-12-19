// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The clipboard (clipboard::pasteboard): the one place the plugin reaches it, for every copy and paste.
//
// Tests: ADIFLINT_TEST_PASTEBOARD names a pasteboard of the harness's own, used in place of the general one.
#pragma once

#import <Cocoa/Cocoa.h>

namespace clipboard {

/// The general pasteboard; in the tests, the pasteboard ADIFLINT_TEST_PASTEBOARD names, so a run never reads or writes the clipboard
/// of the Mac it runs on.
NSPasteboard *pasteboard();

}  // namespace clipboard
