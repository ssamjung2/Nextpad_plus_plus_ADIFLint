// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// Awards: a task window of the badges of the awards online services report, a section a site, each site's awards its own
// programme's: ClubsOTA's, eQSL.info's, ARRL's DXCC awards from your LoTW DXCC record, POTA's from Your Station's public
// profile, and QRZ.com's four, estimated from the open log. No site serves badge images, so each is drawn (UI/BadgeArt.h).
//
// Settings:    awardsSite, awardsShow (stored keys: never renamed)
// Identifiers: awards.window, awards.site, awards.show, awards.view
// Network:     only when the window opens (again after ten minutes) or on Refresh, through Services/Lookup.h and
//              Foundation/Network.h's sessions: ClubsOTA's and eQSL.info's APIs (your token or key), LoTW's DXCC credits
//              (your LoTW sign-in) and POTA's profile (only the callsign); nothing to QRZ.com.
// Sources:     adif_services.h, each fact with its page and the date read; docs/reference/awards.md, "Awards".
#pragma once

#import <Cocoa/Cocoa.h>

namespace awards {

/// Shows the Awards window (the menu's Awards...), made the first time. It asks the sites when it first opens, and again
/// when it opens more than ten minutes after they were last asked; QRZ.com's count is made again each time.
void cmdAwards();
/// The active log was checked again, or another became active: while the window shows, QRZ.com's count follows it, half a
/// second after the last call.
void documentChanged();

}  // namespace awards
