// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// Settings' Spot Sources page: a card for each spot source, in the order dragged, and Add Spot Source with a DX cluster node's form.
//
// Hosting:     a page of the Settings window (Settings/PageTable.mm, key spot-sources), made the first time it is needed; its group
//              can be lent to the Spot Configuration panel (Settings/SectionPanels.mm).
// Identifiers: settings.spots (.help, .add, .cards); each card's switch settings.spots.<source> or .switch.<id>; a node's controls
//              settings.spots.<id>.…; the pills settings.spots.capability.…; Add Spot Source's settings.spots.add.…
// Settings:    spotsOrder, and through Services/Spots.h's setConfig the sources' spots… keys and spotsCluster.<id>.… (stored keys:
//              never renamed).
#pragma once

#import "Settings/SettingsPage.h"

@class ADIFCardColumn;

/// Settings' Spot Sources page (page table key spot-sources).
@interface ADIFSpotSourcesPage : ADIFSettingsPage
/// Its group, settings.spots, which Settings' link to the spot sources focuses.
@property(nonatomic, readonly) NSStackView *spotsView;
/// The cards, a card a source, reordered by dragging, its keys, its menu or VoiceOver's actions.
@property(nonatomic, readonly) ADIFCardColumn *spotsCards;
/// Every control as saved, the cards made again where what they show changed (a card being dragged waits), and their states.
- (void)fillSpots;
/// Each source's pills as saved: off with its switch, waiting for what it needs (a callsign, a grid square, a node), else ready;
/// the node New QSO posts to says Used for spotting.
- (void)fillSpotsPills;
/// ClubsOTA's and HRDLog.net's cards made again as their accounts now are.
- (void)accountsChanged;
/// While a card is dragged: the pills as the order on screen would make them, nothing saved.
- (void)refreshSpotPostingPills;
/// The cards dropped or moved: their order saved (spotsOrder), and the nodes put in it (the first that takes spots is used for
/// spotting).
- (void)spotCardsReordered;
@end
