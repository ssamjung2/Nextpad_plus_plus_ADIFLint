// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// Who uploads to LoTW, from ARRL's lotw-user-activity.csv (adif_qsl.h): shown in New QSO's lookup line, the Log Table's
// LoTW column, Activations & Spots and the Map's selected spot, and used by Chasing's ranking. In use whenever a copy is
// downloaded (there is no switch), kept in the plugin config folder as ADIFLint-lotw-users.csv.
//
// Network: ARRL's list (lotw.arrl.org), through Lookup.h's ADIFDownloadLotwUsers (Foundation/Network.h's services session):
//          from Settings → Reference Data → LoTW users (Download, Update), and once a run when the copy is more than a week old.
#pragma once

#import <Foundation/Foundation.h>

#include <string>

/// A list is in use: one was downloaded (there is no switch).
bool ADIFLotwUsersOn(void);
/// The status line for Settings: "186,523 calls, downloaded 2026-10-05." (the copy's date, UTC) or "Not downloaded yet:
/// press Update."
NSString *ADIFLotwUsersStatus(void);
/// Downloads the list, checks it, saves it and uses it; a download that isn't the list leaves the copy in use. Completion on
/// the main queue.
void ADIFUpdateLotwUsers(void (^done)(BOOL ok, NSString *message));
/// The call's last LoTW upload ("2026-07-27"), or "" (no list, or not a user). A list more than a week old is downloaded
/// again in the background, once per run, unless in Offline Mode or on a slow network connection.
std::string ADIFLotwLastUpload(const std::string &call);
/// "LoTW user (last upload 2026-07-27)" for an upload within the last year, "LoTW: last upload 2019-01-02" for an older one,
/// or "".
std::string ADIFLotwNote(const std::string &call);
