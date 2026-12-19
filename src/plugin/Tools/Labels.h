// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// Print QSL Labels (Export... → QSL labels): a label per station for the cards to send, saved as a PDF to print on an Avery
// sheet, then Mark as Sent sets QSL_SENT Y and QSLSDATE (one undo step). A task window in the Export family
// (Tools/Families.h); the sheets and the labels' text are src/core's adif_labels.h.
//
// Settings:    labelSheet, labelClosing (stored keys: never renamed).
// Identifiers: export.labels.window (its frame is kept under it).
#pragma once

namespace labels {

/// Print QSL Labels: its window, on the active log.
void cmdQslLabels();
/// The log changed or another became active: the labels made again while the window shows.
void documentChanged();

}  // namespace labels
