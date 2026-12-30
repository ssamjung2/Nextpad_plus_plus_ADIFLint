// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The Spots panel: the hunt (Services/Hunt.h). Every station on the air it keeps, from POTA's and WWFF's sites and the spot feeds
// (Services/Spots.h), a row a station and band in the columns you choose, marked by what it brings your log; above it the search and,
// behind its Filters button, the hunt's ticks, Needed, the mode, Submode and band strip, which the Map's On the Air shares. A spot
// chosen here is chosen on the Map, and the other way round.
//
// Hosting:   a panel of the console (Windowing/Panels.h); its own window a normal window (HostKind::Window): its filters are typed in.
// Settings:  huntTicks, huntNeeded, spotsFiltersHidden, spotsButtonsHidden, spotsColumns; spotsProgram, spotsSpotholeProgram unread.
// Network:   as it opens, then every minute while it shows: api.pota.app and spots.wwff.co through Services/Lookup.h; and the spot
//            feeds turned on in Settings → Spot Sources while it shows (spotfeeds::setPanelWanted).
// See:       docs/reference/spots.md, "Spots".
#pragma once

#import <Cocoa/Cocoa.h>

#include <string>
#include <utility>
#include <vector>

namespace activationsspots {

/// Shows the panel, made the first time, fetches the sites' spots, and has the panels told it shows (ADIFPanelShownChanged).
void open();
/// Whether the panel shows, in its own window or in a console frame.
bool shown();
/// Opens the panel, or closes it when it shows. The panel table's close calls it, only when the panel shows (PanelTable.mm).
void toggle();
/// The handler a spot used goes to (double-clicked, or Use in New QSO), with its New QSO fields (adif::spotQsoFields: CALL, FREQ,
/// BAND, MODE and SUBMODE; a program's SIG and SIG_INFO with POTA_REF or WWFF_REF; GRIDSQUARE where a plain spot says it). The
/// shell sets it to New QSO's.
void setSpotHandler(void (^handler)(const std::vector<std::pair<std::string, std::string>> &fields));
/// The handler a spot chosen goes to (one row chosen by you, not by chooseStation), with its call and band: the shell has the Map
/// choose it.
void setChooseHandler(void (^handler)(const std::string &call, const std::string &band));
/// Chooses the row of a station on a band (the Map chose it), if the panel shows it; nothing goes back to the choose handler.
void chooseStation(const std::string &call, const std::string &band);
/// The active document changed: the spots are marked again while it shows (the shell calls it with the log tools, a quarter of a
/// second after the last change).
void documentChanged();
/// Its own commands for its frame's ⋯ menu (`inFrame`; the panel table's, Windowing/Panels.h): Show or Hide Filters and Buttons.
void addCommands(NSMenu *menu, bool inFrame);

}  // namespace activationsspots
