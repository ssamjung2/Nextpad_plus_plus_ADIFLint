// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// Start Activation: a program's references, a station profile and a new log (or the open one), then New QSO fills in the
// activation's fields in the console's activation layout; Finish runs Check Log and opens Export Activation Logs. The
// running activation is Services/Station.h's.
//
// Settings:    activationProgram, activationRefs, activationActive, activationLog, activationFolder (stored keys: never
//              renamed); it also sets qsoProfile, New QSO's profile.
// Identifiers: startactivation.window (its frame is kept under it), activation.refs.
// Network:     nothing of its own: Open pota.app Uploads opens pota.app's page in the browser (ADIFOpenURL, refused in
//              Offline Mode).
#pragma once

namespace startactivation {

/// Start Activation...: puts up the console's activation layout and the Start Activation window.
void cmdStartActivation();

}  // namespace startactivation
