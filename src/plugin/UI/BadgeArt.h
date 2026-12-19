// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// Award badges, drawn: no site serves badge images, so each is drawn in the manner of a cloth or enamel award patch, from what
// adif::services::badgeLook makes of the award: a shield (a count of places), an arch (an activity programme) or a round medal
// (a tier), in a gold, bronze, silver, platinum, diamond or sapphire bezel; a night-sky field (or the site's own colour) or a
// daytime scene; an emblem of what is counted (a globe, a flag, a grid, trees and a mast, a summit, an island...); the award's
// short name above and a ribbon below saying what it takes. One not yet earned is drawn muted, with a lock. Every shape is drawn
// here, so it is sharp at any size; no organisation's logo is drawn. AppKit only.
//
// Hosting: the Awards task window's badges (Tools/Awards.mm).
#pragma once

#import <Cocoa/Cocoa.h>

#include "adif_services.h"

#include <string>

/// The badge's width for a height: shields and arches are taller than wide, medals round.
CGFloat ADIFBadgeWidth(const adif::services::BadgeLook &look, CGFloat height);
/// Draws the badge in `rect` of the current context, which must be flipped (y down), as the Awards view is: centred across, as wide
/// as ADIFBadgeWidth gives for the height. `colour` is the site's own colour for the award ("#RRGGBB", ClubsOTA's badge_color; ""
/// none), a shield's field in place of the night sky; `earned` false draws it muted, with a lock.
void ADIFDrawBadge(const adif::services::BadgeLook &look, const std::string &colour, bool earned, NSRect rect);
