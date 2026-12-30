// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The Contest window: a task window that chooses the contest New QSO logs for (ARRL Field Day, Winter Field Day, serial
// numbers, or a contest known by its rules: CQ WW, WPX, ARRL DX, IARU, Sweepstakes, NAQP, Sprint, 10 and 160 m, a QSO
// party) and your exchange, and starts or stops it. While it runs, New QSO asks for the other station's exchange, writes
// the contest's fields and warns of duplicates by its rule (adif_contest.h); Services/RunningContest.h reads it back.
//
// Settings:    contestActive, contestStopped, contestPreset, contestDef, contestId, contestParty, contestSent (stored
//              keys: never renamed)
// Identifiers: contest.window, contest.preset, contest.sent, contest.id, contest.rules
// See:         docs/reference/contests.md, "Contests and Field Day".
#pragma once

#import <Cocoa/Cocoa.h>

#include "adif_contest.h"

#include <string>

namespace contest {

/// Shows the Contest window, made the first time: Start Contest... (after the console's Log Focus layout) and New QSO's
/// Contest... button.
void cmdContest();
/// The active document, an ADI log, was checked again: while the window shows, its counts per band and mode and the next
/// serial number follow.
void documentChanged();

}  // namespace contest
