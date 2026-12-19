// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// IOTA's island groups (adif::IotaGroup), for the Map's IOTA layer. The list is © RSGB and IOTA Ltd, who allow downloading
// it for personal non-commercial use, so none of it ships with the plugin: Settings → Reference Data → IOTA groups
// downloads it, only when asked, into the plugin config folder (ADIFLint-iota-groups.json).
//
// Notifications: ADIFIotaGroupsChangedNotification (Settings posts it).
// Network:       none here: the download is Lookup.h's ADIFDownloadIotaGroups.
#pragma once

#import <Foundation/Foundation.h>

#include "adif_world.h"

#include <vector>

/// The groups downloaded; empty before the first download. Read from the config folder on first use.
const std::vector<adif::IotaGroup> &ADIFIotaGroups(void);
/// The status line for Settings: "1,178 groups, downloaded 2026-10-13." or "Not downloaded."
NSString *ADIFIotaGroupsStatus(void);
/// Downloads the list, checks it (at least one group read), saves it and uses it; a download that isn't the list leaves the
/// copy in use. Completion on the main queue.
void ADIFUpdateIotaGroups(void (^done)(BOOL ok, NSString *message));
/// Posted by Settings when a download of the list succeeded.
extern NSString *const ADIFIotaGroupsChangedNotification;
