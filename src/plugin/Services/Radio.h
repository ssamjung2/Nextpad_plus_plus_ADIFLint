// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The radio, as another program reports it, read-only: Hamlib's rigctld (asked once a second for the frequency, mode and PTT
// over TCP), or the reports MacLoggerDX and N1MM Logger+ broadcast, which Sync Activity hears. New QSO can follow it: when the
// radio's frequency or mode changes, FREQ, BAND, MODE and SUBMODE take the new ones.
//
// Settings:      radioSource, radioRigctld, radioFollow (Settings → Applications).
// Notifications: ADIFRadioChangedNotification.
// Network:       a TCP connection to rigctld at radioRigctld (127.0.0.1:4532, this Mac, by default), not through Foundation/Network.h and
//                not stopped by Offline Mode: only get_freq, get_mode and get_ptt (adif_apps.h), never a command that sets the radio.
// Threading:     called on the main thread, where the state and status are kept; rigctld is asked on a serial queue of its own
//                (ADIFLint.radio), which holds only its socket and hands each answer back on the main queue.
#pragma once

#import <Foundation/Foundation.h>

#include "adif_apps.h"

#include <string>

/// Posted on the main queue when the radio's state or the status line changed.
extern NSString *const ADIFRadioChangedNotification;

namespace radio {

/// Where the radio's state comes from: none, rigctld, MacLoggerDX's Radio Report or N1MM Logger+'s RadioInfo.
enum Source { kOff, kRigctld, kMacLogger, kN1mm };
/// The source chosen (radioSource).
Source source();
/// Chooses the source and saves it; the rigctld link starts or stops at once. Nothing when it is the source already.
void setSource(Source s);
/// rigctld's address, "host:port": "127.0.0.1:4532" by default.
std::string rigctldAddress();
/// Saves rigctld's address; the link starts again with it when rigctld is the source.
void setRigctldAddress(const std::string &hostPort);
/// Whether New QSO follows the radio (on by default).
bool follow();
/// Saves whether New QSO follows the radio.
void setFollow(bool on);

/// The last state heard; its any() is false when nothing has come, or a broadcast source has said nothing for 30 seconds.
const adif::RadioState &state();
/// A line saying what the state is (frequency, mode, split, transmitting, and the source), or why there is none.
std::string status();
/// How the status line reads: -1 fine, 0 off, 1 waiting, 2 a problem.
int statusSeverity();

/// A report Sync Activity heard: taken when its source is the one chosen.
void reported(Source from, const adif::RadioState &s);

/// Starts the chosen source's link or wait, when Nextpad++ is ready (NPPN_READY); nothing when the source is off.
void startIfWanted();
/// Ends the rigctld link and closes its socket, waiting for its queue (NPPN_SHUTDOWN).
void shutdown();

}  // namespace radio
