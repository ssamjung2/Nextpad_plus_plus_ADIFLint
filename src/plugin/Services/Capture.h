// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// Capture, Sync Activity's engine: QSOs other programs log, heard as they announce them (WSJT-X, JTDX, JS8Call, ADIF over
// UDP, N1MM Logger+, MacLoggerDX, logger commands over TCP) or read as they append to a log file, and added to the log you
// choose or to a Sync pipeline's. Settings → Applications (Applications.h) says what it listens to.
//
// Settings:  monitorTarget, monitorRemote, monitorAutoStart, monitorFileOffsets (stored keys: never renamed).
// Files:     ADIFLint-queue.adi in the plugin config folder: the QSOs waiting for their log.
// Network:   it only listens, on UDP and TCP ports: on 127.0.0.1, or on every address for a multicast group, MacLoggerDX's
//            broadcasts or Accept from other computers. It never sends anything.
// Threading: the main queue, all of it: each socket's, timer's and watched file's dispatch source runs there, so the
//            listeners, the rows and the queue are the main thread's.
#pragma once

#import <Foundation/Foundation.h>

#include "adif_capture.h"

#include <deque>
#include <string>
#include <vector>

namespace capture {

/// At NPPN_READY: starts listening when "Start when Nextpad++ starts" is on.
void startIfWanted();
/// Listening.
bool running();
/// Start (Sync Activity's, or the Sync page's): listens, and starts a new Sync session.
void start();
/// Stop: stops listening and ends the Sync session, so Sync's "End of session" accounts are sent what waits.
void stop();
/// QSOs Sync took from a local log file, for another log (each QSO's pipeline and log set): written as captured ones are,
/// listed in the panel, and queued while that log is open in another tab.
void take(std::vector<adif::CapturedQso> qsos);
/// At NPPN_BUFFERACTIVATED: queued QSOs go into their log once it is the active one (on the next turn of the run loop).
void documentActivated();
/// At NPPN_SHUTDOWN: closes every socket and file watch; a WSJT-X QSO still waiting for its pair goes into the queue.
void shutdown();
/// Settings → Applications changed: listens again as they say, when running.
void applicationsChanged();
/// WSJT-X's own log, wsjtx_log.adi (ADIFLINT_TEST_WSJTX_LOG in the tests).
std::string wsjtxLogPath();

// For what shows it (the Sync Activity panel): the engine names no window. The panel reads the rows and the state here,
// does its buttons' work through these calls, and gives a block that refresh() calls, at once, after every change.

/// A QSO heard, as Sync Activity's list shows it.
struct Row {
    /// When it was heard (local time, HH:MM:SS), its source, call, date, time (HHMM), band, mode (the SUBMODE when there is
    /// one), and what became of it.
    std::string when, source, call, date, time, band, mode, result;
    int severity = -1;       ///< the result's, as theme::severity: 0 a duplicate, 1 waiting or nothing to change, 2 not
                             ///< logged or not written, 3 written
    adif::CapturedQso qso;   ///< the QSO as heard
    bool queued = false;     ///< waiting in the queue for its log
    std::string log;         ///< where it went
    int record = 0;          ///< its record in that log (0 none)
    std::string app;         ///< the application it came from (Settings → Applications)
};
/// A listener's line for the panel's headline.
struct ListenerStatus {
    std::string status;  ///< what it listens on ("WSJT-X 2237"), or why it can't
    int severity = -1;   ///< 2 when it can't
};
/// Sets the one block refresh() calls: set when the panel makes its window, none until then.
void onChange(void (^block)(void));
/// Something changed: each application's status for Settings (Applications.h), then the block.
void refresh();
/// The QSOs heard, newest first (500 at most).
const std::deque<Row> &rows();
/// Clear List.
void clearRows();
/// Each listener's line, for the headline.
std::vector<ListenerStatus> listenerStatus();
/// Each watched file's line: its name, or what it waits for.
std::vector<std::string> watchStatus();
/// The log captured QSOs go into ("" none chosen).
std::string target();
/// The files the applications watch: none can be the target.
std::vector<std::string> watchedFiles();
/// The QSOs waiting for their log.
size_t queuedCount();
/// Writes the queue into its logs, those that can be written now.
void flush();
/// The last thing that happened, for the status line.
const std::string &note();
/// The note's severity, as theme::severity (-1 none).
int noteSeverity();
/// Sets the note and its severity.
void setNote(const std::string &text, int severity);
/// Clears the note's text only.
void clearNote();

}  // namespace capture
