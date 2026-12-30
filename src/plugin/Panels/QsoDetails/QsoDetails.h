// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The QSO Details panel: who New QSO's contact is, why the contact is worth having, and the QSOs logged with the call
// (UI/QsoDetailsView.h), worked out by New QSO only while the panel shows; its window made when it first opens.
//
// Hosting:   a panel of the console (Windowing/Panels.h); its own window a panel (HostKind::Panel). The panel table opens it through
//            adifhost::openQsoDetails (PanelTable.mm), which then has New QSO work the details out.
// See:       docs/reference/panels.md, "QSO Details".
#pragma once

namespace qsodetails {

/// Whether the panel shows, in its own window or in a console frame: while it does, New QSO works its details out
/// (newqso::updateQsoDetails asks panels::shown). False until it is first opened.
bool shown();
/// Shows the panel with the current QSO's details (currentqso::details), made the first time, and has the panels told it shows
/// (ADIFPanelShownChanged).
void open();
/// Opens the panel, or closes it when it shows. The panel table's close calls it, only when the panel shows (PanelTable.mm).
void toggle();

}  // namespace qsodetails
