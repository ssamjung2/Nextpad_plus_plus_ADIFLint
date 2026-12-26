// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The running contest, as the Contest window (Tools/Contest) started it: what New QSO asks for and writes, and what
// Operating Aids say, read from its settings.
//
// Settings: contestActive, contestPreset (FD, WFD, SERIAL or DEF), contestDef (a defined contest's CONTEST_ID), contestId
//           (Serial's CONTEST_ID), contestParty (a QSO party's id) and contestSent (your exchange): the Contest window's,
//           read here.
#pragma once

#include "adif_contest.h"

#include <string>

namespace runningcontest {

/// The running contest; its preset is None when none is running.
adif::ContestSetup setup();
/// What New QSO and Operating Aids call it: "ARRL Field Day, sending 1D IL"; Serial with its CONTEST_ID in brackets and no
/// exchange; a QSO party with its id in brackets; "" when none is running.
std::string label();
/// Ends the running contest, as the Contest window's Stop does: New QSO empties the contest's rows once. Nothing when none runs.
void end();
/// The preset a contestPreset value names ("FD", "WFD", "SERIAL", "DEF"); None for any other. The Contest window uses it too.
adif::ContestPreset presetFrom(const std::string &s);
/// Whether a defined contest is a QSO party (CONTEST_ID QSO-PARTY, its party in partyId). The Contest window uses it too.
bool isParty(const adif::ContestSetup &s);

}  // namespace runningcontest
