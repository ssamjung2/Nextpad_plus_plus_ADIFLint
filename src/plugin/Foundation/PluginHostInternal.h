// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// What Foundation/PluginHost.mm shares with the shell, which chooses the ADIF version and follows the spec tables (ADIFLint.mm).
#pragma once

namespace adifhost {

/// The ADIF version the checks follow and new logs declare, set as ADIFLint.ini says (Settings → Linting, Check Log): the newest,
/// unless one is chosen; "file", each log's own ADIF_VER.
void applySpecVersion();

}  // namespace adifhost
