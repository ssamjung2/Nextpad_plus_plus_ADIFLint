// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// Settings → Applications, as the plugin keeps it: the programs added (adif_applications.h's instances), what each is doing
// (Capture, Sync Activity's listeners, says), and the radio they choose for New QSO. Saving the list makes Sync Activity
// listen again as it says, when it is listening. Foundation only.
//
// Hosting:       the page is Settings/Pages/ApplicationsPage.mm; Sync Activity shows each one's state.
// Settings:      applications, application.<id>.… (stored keys: never renamed); Sync Activity's keys of 1.10 and earlier,
//                when it was Monitor, read once (applicationsMoved).
// Notifications: ADIFApplicationsChangedNotification.
#pragma once

#import <Foundation/Foundation.h>

#include "adif_applications.h"

#include <string>
#include <vector>

/// The list, or what one is doing, changed: posted on the main queue, once for a burst of changes.
extern NSString *const ADIFApplicationsChangedNotification;

namespace applications {

/// The applications added, in their order: read from the settings once, then kept in memory. The first time, they are made
/// from Sync Activity's settings of 1.10 and earlier and the radio's source, and kept at once.
const std::vector<adif::apps::Instance> &instances();
/// The application with this id; nullptr when none has it.
const adif::apps::Instance *instance(const std::string &id);
/// Keeps the list (a removed one's settings go too), then chooses the radio New QSO follows (rigctld switched on, else
/// N1MM Logger+'s or MacLoggerDX's with New QSO follows its radio ticked, else none), makes Sync Activity listen again as
/// it says when it is listening, and posts ADIFApplicationsChangedNotification.
void setInstances(const std::vector<adif::apps::Instance> &list);
/// The tests' first port, from ADIFLINT_TEST_PORTS; 0 when it isn't set.
int testBase();
/// WSJT-X's own log file (Capture.h's wsjtxLogPath).
std::string wsjtxLogPath();

/// What one is doing, for its card and Sync Activity.
enum State { kOff, kStopped, kListening, kHearing, kProblem };
/// What one is doing, with its line of detail.
struct Status {
    State state = kOff;     ///< what it is doing
    std::string line;       ///< "Listening on 127.0.0.1:2237", "port 2237 is in use by another program"...
    double lastHeard = 0;   ///< CFAbsoluteTime of its last message; 0 none yet
    size_t messages = 0;    ///< messages heard from it (each datagram, decodes included) since Sync Activity last listened
};
/// What one is doing: Hearing only while it was heard in the last minute, else Listening.
Status status(const std::string &id);
/// Its state in a word, as Settings' card and Sync Activity's source both say it: Off (switched off), Ready (on, Sync Activity
/// stopped), Listening, Hearing or Needs attention. rigctld's card says the radio's state instead.
NSString *stateWord(const adif::apps::Instance &i);
/// Sets what one is doing (Capture, as its listener starts, stops or fails); Listening heard in the last minute is
/// Hearing. Posts ADIFApplicationsChangedNotification when it changes.
void setStatus(const std::string &id, State state, const std::string &line);
/// A message from it arrived: Listening becomes Hearing, and its count goes up.
void heard(const std::string &id);
/// Sync Activity stopped or started listening again: every status and count from nothing.
void clearStatus();

}  // namespace applications
