// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// What the sites with awards say of yours, each its own programme's: ClubsOTA, eQSL.info, ARRL's DXCC credits (LoTW), Parks on the
// Air, and QRZ.com's four, counted from the open log. Asked for the Awards window and the Logbook's Awards; an online site's last
// answer is kept (award-sites.json in the plugin's folder), so the Logbook asks again only after a day.
//
// Network:   Services/Lookup.h's requests: ClubsOTA's and eQSL.info's APIs (your token or key), LoTW's DXCC credits (your LoTW
//            sign-in), POTA's profile (only the callsign); nothing to QRZ.com. Refused in Offline Mode.
// Threading: called on the main thread.
// Sources:   adif_services.h, each fact with its page and the date read; docs/reference/awards.md, "Awards".
#pragma once

#import <Cocoa/Cocoa.h>

#include "adif_services.h"

#include <string>
#include <vector>

/// A site's answer came, or it is being asked.
extern NSNotificationName const ADIFAwardSitesChangedNotification;

namespace awardsites {

enum : size_t { kClubsota, kEqslInfo, kLotw, kPota, kQrz, kSites };

/// A site and what it last said.
struct Site {
    const char *id = "";    ///< the catalog's integration ("pota": none, Your Station's callsign is enough)
    const char *name = "";
    const char *note = "";  ///< whose awards they are (translated where shown)
    std::string website;    ///< its awards page
    std::vector<adif::services::Award> awards;
    std::string message;    ///< what is missing, or what went wrong ("" fine)
    int severity = -1;      ///< the message's: -1 none, 0 a note, 1 something to do, 2 a failure
    bool loading = false;   ///< being asked
    double at = 0;          ///< its last answer (Unix seconds); 0 none
    std::string who;        ///< the callsign it was asked for
    double tried = 0;       ///< when it was last asked, answered or not
    bool triedSetUp = false;  ///< whether its account was set up then
    unsigned run = 0;       ///< the round of asking an answer belongs to: an earlier round's is ignored
};

const Site &site(size_t k);
/// Whether what a site needs is set up: its account, or Your Station's callsign (POTA).
bool setUp(size_t k);
/// Asks a site now (QRZ.com: counts the open log again).
void ask(size_t k);
/// Asks a site whose last answer is over a day old, or another callsign's; never in Offline Mode, nor within the hour of a try.
void askIfOld(size_t k);
/// When a site last answered: "14:02" today, "2026-12-27 14:02" before, UTC; "" never.
std::string answeredAt(const Site &s);

}  // namespace awardsites
