// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// Spotting as New QSO logs a QSO, for each of its boxes that is ticked (they stay as you leave them): the station you worked,
// on the DX cluster; yourself, during a POTA activation, on pota.app and ClubsOTA; your frequency, mode and rig, on HRDLog.net
// On Air; and the QSO, on the map of the OpenHamClock you run. The rules each follows are beside afterLog. Spot Myself, asked for
// on the Activation view's toolbar, spots you the same way. AppKit and Foundation.
//
// Settings: spotClusterOnLog, spotPotaOnLog, spotClubsotaOnLog, spotHrdlogOnLog, spotOpenHamClockOnLog (the boxes).
// Network:  a dx command on the DX cluster's connection (Services/Spots.h); ClubsOTA's POST /spots, HRDLog.net On Air and
//           OpenHamClock's QSO layer (Services/Lookup.h, through Foundation/Network.h's sessions); pota.app opened in the browser.
#pragma once

#import <Cocoa/Cocoa.h>

#include "adif_profiles.h"

#include <string>

namespace logspot {

/// What each box can do now, for a QSO with these fields (the window's, then the station's and those carried from the last
/// record): whether it can spot, and its tooltip (what it does, or why it can't).
struct Ready {
    bool cluster = false, pota = false, clubsota = false, hrdlog = false, openhamclock = false;  ///< whether each box can spot now
    /// Whether the last three boxes show: their account is set up and on (Settings → Accounts), and for ClubsOTA and HRDLog.net
    /// their source is on in Settings → Spot Sources.
    bool clubsotaShown = false, hrdlogShown = false, openhamclockShown = false;
    std::string clusterTip, potaTip, clubsotaTip, hrdlogTip, openhamclockTip;  ///< each box's tooltip
};
/// What each box can do for a QSO with `fields`. `contest` while a contest runs: it stops every box but OpenHamClock's.
/// Main thread.
Ready ready(const adif::FieldList &fields, bool contest);

/// What is ticked (and, for the caller, can be: ready()'s).
struct Wanted {
    bool cluster = false, pota = false, clubsota = false, hrdlog = false, openhamclock = false;  ///< each box
};

/// After logging a QSO with these fields: spots what is ticked and can be. `said` gets what was done (nothing ticked or nothing
/// possible: not called), then again as each service answers, on the main queue. Main thread.
///
/// The station worked goes on the DX cluster's connection as a dx command, while the cluster is connected, and never your own
/// callsign (DXSpider's manual asks for the station "you have worked or heard, (ie not your own callsign!)"). During a POTA
/// activation, pota.app opens in your browser for you to spot yourself (POTA lets activators spot themselves there, and
/// documents no way for programs to post spots), and ClubsOTA gets your spot at the park (its POST /spots: adif_services.h).
/// HRDLog.net On Air gets your frequency, mode and rig (adif_upload.h); OpenHamClock's QSO layer gets the QSO
/// (adif_services.h).
///
/// Nothing is sent during a contest (contests limit spotting) or in Offline Mode, except to OpenHamClock, your own display,
/// which a contest doesn't stop (Offline Mode does). Never a station spotted from here on that band in the last 10 minutes,
/// nor pota.app or ClubsOTA again for the same park, band and mode within 10 minutes, nor On Air again for the same frequency
/// and mode within 5.
void afterLog(const adif::FieldList &fields, bool contest, const Wanted &wanted, void (^said)(const std::string &text));

/// Spot Myself (the Activation view's toolbar), for New QSO's fields with the station's: empty when it can spot, else why not (in
/// Offline Mode, during a contest, with no POTA park, or with no FREQ).
std::string spotMyselfBlocked(const adif::FieldList &fields, bool contest);
/// Spots you at your park, as asked: pota.app opened in your browser (even if it was within 10 minutes; that time is kept, so
/// logging doesn't open it again), and ClubsOTA posted when its account and source are on (not again for the same park, band and
/// mode within 10 minutes). Nothing when spotMyselfBlocked says why not. `said` as afterLog's. Main thread.
void spotMyself(const adif::FieldList &fields, bool contest, void (^said)(const std::string &text));

/// The boxes as saved (spotClusterOnLog, spotPotaOnLog, spotClubsotaOnLog, spotHrdlogOnLog, spotOpenHamClockOnLog): off at
/// first.
Wanted wanted();
/// Saves the boxes.
void setWanted(const Wanted &w);

}  // namespace logspot
