// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// Settings' Applications page (key "applications"): the programs on this Mac that Sync Activity listens to, a card each in an order
// of your own, the two settings they share, and Add Application, the sheet that adds one from the programs ADIF Lint knows.
//
// Settings:    applications and application.<id>.* (adif_applications.cpp), monitorRemote, radioFollow (stored keys: never renamed).
// Identifiers: settings.applications (.help, .remote, .follow, .add, .cards, .none); a card's controls settings.apps.<id>.<part>;
//              Add Application settings.applications.add.window (.list, .cancel), a program's card apps.add.<program>.
#pragma once

#import "Settings/SettingsPage.h"

@class ADIFCardColumn;

/// Settings' Applications page.
@interface ADIFApplicationsPage : ADIFSettingsPage
/// Its group, which Settings' showSource: brings into view and focuses.
@property(nonatomic, readonly) NSStackView *appsView;
/// Its cards, one for each application, in the applications' order.
@property(nonatomic, readonly) ADIFCardColumn *appsCards;
/// The cards' order on screen given to the applications, as a card is dropped after a drag.
- (void)appCardsReordered;
@end
