// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// Settings' Database page (key "database"): ADIF Lint's own database on this Mac (Services/LocalDB.h): its local logbooks, a card
// each, the spots it records, and its backups.
//
// Settings:    dbRecordSpots, dbKeepSpotDays, dbAutoBackup (stored keys: never renamed).
// Identifiers: settings.database (.help, .add, .problem, .none, .file), settings.db.books, a logbook's settings.db.book.<id>.<part>;
//              settings.database.data, settings.db.spots (.switch, .keep, .clear), settings.db.backup (.switch, .now, .restore,
//              .show, .check), and the lines settings.db.status.db.spots and settings.db.status.db.backup.
#pragma once

#import "Settings/SettingsPage.h"

/// Settings' Database page.
@interface ADIFDatabasePage : ADIFSettingsPage
@end
