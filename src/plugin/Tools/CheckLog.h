// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// Check Log: a task window listing every problem in the active log, with the ADIF version it is checked against and the
// known repairs (MODE USB → MODE SSB, SUBMODE USB; 2026-10-06 → 20261006...), the ticked ones applied together as one undo
// step, and Fix Field Lengths.
//
// Hosting:     the menu's Check Log..., Start Activation's Finish, and an ADI file's first activation when Settings →
//              Linting asks for it (checkLogOnOpen).
// Settings:    checkLogGroup (stored key: never renamed)
// Identifiers: checklog.window, checklog.version
// See:         docs/reference/checking.md, "Checking and repairing".
#pragma once

namespace checklog {

/// Shows Check Log, made the first time, with the active document checked as ADIF whatever its extension.
void cmdCheckLog();
/// The active document was checked again, or another became active: while the window shows, its list is made again 0.3 s
/// after the last call, the ticks kept.
void documentChanged();

}  // namespace checklog
