// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The fixture's checks: their counts and how they are reported, each failure as "FAIL <file>:<line>: <message>", the file under
// tests/harness/ (an editor opens it, as a compiler's), and with ADIFLINT_TEST_VERBOSE each passing check as
// "ok <file>:<line>: <message>". The declarations and the CHECK macro are in Harness.h.

#import "Harness.h"

int gFailures = 0, gChecks = 0;
bool gVerbose = false;
bool gQuiet = false;

const char *harnessPath(const char *file) {
    const char *at = std::strstr(file, "tests/harness/");
    return at ? at + std::strlen("tests/harness/") : file;
}
