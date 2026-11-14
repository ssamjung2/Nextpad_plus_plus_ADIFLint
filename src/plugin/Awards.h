// Awards: the award badges of the online services that report them, one section a site: ClubsOTA (its award
// definitions, public, and the ones you have earned, with a token's awards:read), eQSL.info (its catalogue, your
// progress toward each, and the certificates issued to you, with a key's awards:read and certificates:read), LoTW
// (ARRL's DXCC awards, counted from the credits on your DXCC record), POTA (Your Station's public profile: the awards
// earned, then the next tiers) and QRZ.com (its four awards, estimated from the open log's QSOs QRZ.com confirmed: it
// has no interface for programs to read them). Each site's awards are its own programme's, never another's: ClubsOTA's
// are not POTA's, eQSL.info's not ARRL's or eQSL.cc's (eQSL.cc's eAwards, HamAward's and HAMLOG's are shown only on
// their websites; none documents an interface for programs).
//
// No site serves badge images, so each badge is drawn (BadgeArt.h), from what adif::services::badgeLook makes of the
// award; ClubsOTA's in the colour it gives each (badge_color). Nothing is fetched until the window opens or Refresh is
// pressed.
// The requests and their sources are in adif_services.h; Lookup.mm sends them. AppKit only.
#pragma once

#import <Cocoa/Cocoa.h>

namespace awards {

void cmdAwards();        // the menu's Awards...
void documentChanged();  // the log changed or another became active: QRZ.com's count follows it

}  // namespace awards
