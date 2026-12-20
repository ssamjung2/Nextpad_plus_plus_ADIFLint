// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// Enrich Log: fills the fields a log's records lack (name, QTH, state, county, grid, country and DXCC, zones, IOTA,
// continent, latitude and longitude) from QRZ.com's or HamQTH's callbook, or from the country data offline, as proposed
// changes to review before Apply writes them as one undo step.
//
// Hosting:  the menu's Enrich Log...; its window is Tools/EnrichLogWindow.h.
// Settings: enrichLast (stored key: never renamed)
// Network:  through Services/Lookup.h's callbook client and Foundation/Network.h's sessions, to QRZ.com's XML service or
//           HamQTH's: your username and password to sign in, then each call looked up, a few at a time. Country Data sends
//           nothing.
// See:      docs/USER_GUIDE.md, "Enrich".
#pragma once

namespace enrichlog {

/// Opens Enrich Log... with the source used last (QRZ.com at first); its window's Enrich from popup switches source.
void cmdEnrich();
/// Another document became active: the window names it, unless its lookups are running.
void documentActivated();
/// A credential was saved or removed in Settings for a source (an ADIFSource): the window shows its account again, and
/// when it is the window's source, the next lookups sign in again (unless lookups are running).
void accountChanged(long changed);

}  // namespace enrichlog
