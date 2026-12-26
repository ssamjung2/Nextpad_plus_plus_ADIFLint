// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// QSO Details' content: the view the panel's own window, or its console frame, shows (QsoDetails.h).
#pragma once

#import <Cocoa/Cocoa.h>

#import "Services/CurrentQso.h"

/// QSO Details' view: who New QSO's contact is, and why the contact is worth having, as the Map's selected panel says it for a
/// spot. A column of sections that wrap at the frame's width: the call and who it is; the reasons, each with its mark; the lookup's
/// facts; this QSO; the QSOs logged with the call. It shows the details again each time New QSO works them out
/// (ADIFCurrentQsoChangedNotification, its Details part). While QSOs are chosen in the Log Table (Services/ChosenQso.h) it shows the
/// first of them instead, under a line naming it and Back to New QSO (`qsodetails.chosen`, `qsodetails.back`).
@interface ADIFQsoDetailsView : NSView
/// Shows `d`; with no call, a hint to type one in New QSO.
- (void)show:(const currentqso::Details &)d;
@end
