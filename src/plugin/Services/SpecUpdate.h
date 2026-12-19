// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// Newer ADIF versions (adif_spec_update.h): looked for on adif.org.uk once a week (unless switched off, offline or on a slow
// connection) and when Settings asks; one that is out is downloaded, read into the checks' tables, checked against its own test
// QSOs, and kept in the plugin config folder (ADIF/NNN/), so later runs have it without the network.
//
// Settings:      adifCheckWeekly (its chore follows it), adifCheckedAt, adifUpdateNote.
// Identifiers:   org.nextpad.adiflint.chore.adifcheck, the weekly look's chore (Foundation/Chores.h), asked each day.
// Notifications: ADIFSpecUpdateChangedNotification.
// Network:       adif.org.uk: its latest release's number, then a newer release's resources archive (Foundation/Network.h).
// Threading:     the main thread, the chore's work too, but for a release's archive unpacked (ditto) on a global queue, its
//                result back on the main queue.
#pragma once

#import <Foundation/Foundation.h>

#include <string>

/// Posted on the main queue when a look starts or ends, or a kept version was read.
extern NSString *const ADIFSpecUpdateChangedNotification;

namespace adifupdates {

/// At NPPN_READY: uses a newer version kept from an earlier run, looks when the weekly look is due, and schedules its chore
/// while adifCheckWeekly is on (following the setting from then on).
void startIfWanted();
/// At NPPN_SHUTDOWN: stops the chore and stops following adifCheckWeekly.
void shutdown();
/// Settings' Check Now: looks now. `done` on the main queue with a sentence to show (at once when offline or on a slow
/// connection); not called while a look is already under way.
void checkNow(void (^done)(BOOL ok, NSString *message));
/// Whether the weekly look is on (adifCheckWeekly): on unless switched off.
bool weekly();
/// Switches the weekly look on or off; saved, and its chore follows.
void setWeekly(bool on);
/// What is known, in a sentence or two: what the last look, or the kept version read, said (adifUpdateNote); before either,
/// the newest version ADIF Lint knows.
std::string status();
/// Whether a look is under way.
bool checking();

}  // namespace adifupdates
