// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// Import from LoTW, QRZ.com Logbook, eQSL, eQSL.info and DxQSO: the QSOs the site holds for you downloaded, then, after a
// review, the ones the log lacks added and the ones it has given the site's confirmation, in one undo step (eQSL.info and
// DxQSO confirm nothing: those QSOs are marked as on the site). A task window for each site, in the Import family
// (Tools/Families.h); the ADIF work is src/core's adif_import.h.
//
// Network:     through Services/Lookup.h's ADIFDownloadSiteQsos (Foundation/Network.h's sessions and User-Agent): your
//              account's credentials and, where the site takes them, the dates asked for, to the site chosen.
// Identifiers: import.lotw.window, import.qrz.window, import.eqsl.window, import.eqslinfo.window, import.dxqso.window.
#pragma once

namespace imports {

/// Import from LoTW: your QSOs uploaded there, confirmed or not, with LoTW's confirmations.
void cmdImportLotw();
/// Import from QRZ.com Logbook: every record of your logbook, with its confirmations.
void cmdImportQrzLogbook();
/// Import from eQSL: the eQSLs others sent you (your eQSL.cc InBox).
void cmdImportEqsl();
/// Import from eQSL.info (not eQSL.cc): your QSOs there, with no confirmations.
void cmdImportEqslInfo();
/// Import from DxQSO: your DxQSO log, with no confirmations; DxQSO sends it whole, and only the dates asked for are kept.
void cmdImportDxqso();

/// The active document changed or another became active: each window showing a download plans it again against the log,
/// its ticks kept, 0.3 s after the last call.
void documentChanged();

}  // namespace imports
