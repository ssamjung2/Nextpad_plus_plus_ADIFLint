// Spotting as New QSO logs a QSO, for each of its boxes that is ticked (they stay as you leave them):
// - the station you worked, on the DX cluster connection (a dx command; never your own callsign:
//   DXSpider's manual asks for the station "you have worked or heard, (ie not your own callsign!)"),
//   when the cluster is connected;
// - yourself, during a POTA activation, on pota.app in your browser (POTA lets activators spot
//   themselves there, and documents no way for programs to post spots);
// - yourself, at the park you activate, on ClubsOTA (its POST /spots: adif_services.h);
// - your frequency, mode and rig, on HRDLog.net On Air (adif_upload.h);
// - the QSO, on the map of the OpenHamClock you run (its QSO layer: adif_services.h).
// The last three show only while their account is set up and on (Settings, Accounts).
// Never during a contest (contests limit spotting) or in offline mode, except OpenHamClock, which is
// your own display (offline mode still stops it); never a station already spotted on that band in the
// last 10 minutes, nor pota.app or ClubsOTA again for the same park, band and mode within 10 minutes,
// nor On Air again for the same frequency and mode within 5.
// AppKit and Foundation.
#pragma once

#import <Cocoa/Cocoa.h>

#include "adif_profiles.h"

#include <string>

namespace logspot {

// What each box can do now, for a QSO with these fields (the window's, then the station's and
// those carried from the last record): whether it can spot, and its tooltip (what it does, or
// why it can't).
struct Ready {
    bool cluster = false, pota = false, clubsota = false, hrdlog = false, openhamclock = false;
    bool clubsotaShown = false, hrdlogShown = false, openhamclockShown = false;  // their account is set up and on
    std::string clusterTip, potaTip, clubsotaTip, hrdlogTip, openhamclockTip;
};
Ready ready(const adif::FieldList &fields, bool contest);

// What is ticked (and, for the caller, can be: ready()'s).
struct Wanted {
    bool cluster = false, pota = false, clubsota = false, hrdlog = false, openhamclock = false;
};

// After logging a QSO with these fields: spots what is ticked and can be. `said` gets what was
// done (nothing ticked or nothing possible: not called), then again as each service answers.
void afterLog(const adif::FieldList &fields, bool contest, const Wanted &wanted, void (^said)(const std::string &text));

// The boxes, saved in ADIFLint.ini ("spotClusterOnLog", "spotPotaOnLog", "spotClubsotaOnLog",
// "spotHrdlogOnLog", "spotOpenHamClockOnLog"): off at first.
Wanted wanted();
void setWanted(const Wanted &w);

}  // namespace logspot
