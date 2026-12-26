// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The logged QSOs chosen in the Log Table: QSO Details and the Static Map show them in place of New QSO's contact until Back to
// New QSO, a new contact typed in New QSO, or another log. And Edit in QSO Panel, handed to New QSO, and Show on World Map,
// handed to the plugin (the Map is another panel's).
//
// Notifications: ADIFChosenQsoChangedNotification.
#pragma once

#import <Foundation/Foundation.h>

#import "Services/CurrentQso.h"

#include "adif_place.h"
#include "adif_tools.h"

#include <string>
#include <vector>

/// Posted at once, on the main thread, when the QSOs chosen change (chosenqso::chosen).
extern NSString *const ADIFChosenQsoChangedNotification;

namespace chosenqso {

/// The QSOs chosen in the Log Table, its records as it showed them, in the order shown; empty: the panels show New QSO's contact.
const std::vector<adif::Record> &chosen();
/// Chooses `records` (the Log Table's selection; none: as clear()). Posts when they differ from those chosen.
void choose(const std::vector<adif::Record> &records);
/// Back to New QSO's contact. Posts when QSOs were chosen.
void clear();

/// Where a logged QSO's contact is, by its fields: LAT and LON, its grid, its park, else its country (adif::contactPlace).
adif::ContactPlace placeOf(const adif::Record &r);
/// Where its own station was: MY_LAT and MY_LON, else MY_GRIDSQUARE, else Your Station's grid, else the Map's home (the log's
/// most used MY_GRIDSQUARE). False when nothing says.
bool homeOf(const adif::Record &r, double *lat, double *lon);
/// What names the first chosen QSO: "Logged QSO #3: K7BKV, 2025-06-16 15:04", then ", and 4 more" when more are chosen; "" none.
std::string heading();
/// What QSO Details shows of the first chosen QSO: who and where (its NAME, QTH, STATE, country), its grid, distance, park and
/// confirmations, the QSO as logged, and your QSOs with the call in the log. Empty when none is chosen.
currentqso::Details details();

/// Edit in QSO Panel: New QSO edits `record`, as the Log Table showed it (its handler; nothing before New QSO has set one).
void edit(const adif::Record &record);
/// New QSO's: what Edit in QSO Panel calls.
void setEditHandler(void (^handler)(const adif::Record &record));
/// Show on World Map (the Log Table's rows' menu): the World Map view, with the QSO numbered `record` (1-based, in the active log)
/// chosen on the Map (its handler; nothing before the plugin has set one).
void showOnMap(int record);
/// The plugin's: what Show on World Map calls.
void setShowOnMapHandler(void (^handler)(int record));

}  // namespace chosenqso
