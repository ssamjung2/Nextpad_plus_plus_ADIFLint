// Awards: the award badges of the online services that report them, one section a site: ClubsOTA (its award
// definitions, public, and the ones you have earned, with a token's awards:read) and eQSL.info (its catalogue, your
// progress toward each, and the certificates issued to you, with a key's awards:read and certificates:read). Each
// site's awards are its own programme's, never another's: ClubsOTA's are not POTA's, eQSL.info's not ARRL's or
// eQSL.cc's (eQSL.cc's eAwards are shown only on its website; it has no interface for programs to read them).
//
// Neither site serves badge images, so the badges are drawn here: ClubsOTA's in the colour it gives each award
// (badge_color), eQSL.info's in the accent colour. Nothing is fetched until the window opens or Refresh is pressed.
// The requests and their sources are in adif_services.h; Lookup.mm sends them. AppKit only.
#pragma once

#import <Cocoa/Cocoa.h>

namespace awards {

void cmdAwards();  // the menu's Awards...

}  // namespace awards
