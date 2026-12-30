// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// Sync: the Logs pipelines Settings → Sync keeps (adif_sync.h), run while Nextpad++ runs, whether or not a window shows them.
// A QSO an application logs (Capture.h) goes to the pipelines that take its QSOs: each runs its steps on it, writes it into
// its log (the outbox: nothing goes to a service without being in a log), adds it to its local logbooks and keeps it in the
// local database's outbox for each account. An account is sent its QSOs when its timing says, at the rate its service allows,
// retried with backoff when the service is busy and stopped when it refuses the account; a QSO sent is marked in its log.
//
// Settings:      syncPipelines and each pipeline's sync.<id>.… keys (adif_settings.h), through adif::sync's load and save.
// Notifications: ADIFSyncChangedNotification.
// Network:       QRZ.com Logbook, Club Log and eQSL: each account's QSOs, through Services/Lookup.h (Foundation/Network.h).
// See:           docs/design/SYNC_PLAN.md, sections 3 to 6.
#pragma once

#import <Cocoa/Cocoa.h>

#include "adif_capture.h"
#include "adif_sync.h"

#include <string>
#include <vector>

/// Posted on the main queue when the pipelines change, or what one of their destinations is doing does.
extern NSString *const ADIFSyncChangedNotification;

namespace syncengine {

/// The pipelines, as Settings → Sync keeps them (ADIFLint.ini), read once.
std::vector<adif::sync::Pipeline> pipelines();
/// Saves the pipelines; a removed one's outbox and its accounts' state are forgotten. Posts ADIFSyncChangedNotification.
void setPipelines(const std::vector<adif::sync::Pipeline> &list);

/// The accounts a pipeline can send to in this version, by their integration ids (qrz-logbook, clublog, eqsl).
std::vector<std::string> accountsSupported();

/// Capture asks, for each QSO an application sent: a copy for each pipeline (switched on, with a log) that takes that
/// application's QSOs, its steps run and its pipeline and log set; the QSO as it came when no pipeline takes it.
std::vector<adif::CapturedQso> assign(const adif::CapturedQso &q);
/// Capture tells: these QSOs were added to `log` for `pipeline`. They go to its local logbooks and its accounts' outbox, and
/// those due as logged are sent at once. Only the QSOs a pipeline took in are sent, never a log's older ones; one the log
/// already says was sent (Y) or must not be (N) isn't sent.
void written(const std::string &pipeline, const std::string &log, const std::vector<adif::FieldList> &qsos);

/// What sending QSOs already logged through a pipeline would do, for the question the Logbook asks first.
struct SendPlan {
    std::string name;     ///< the pipeline's name
    std::string refused;  ///< why it can't take them (gone, off, no log), in words; empty when it can
    std::string detail;   ///< what happens to them, in words: its steps, then where they go and when
};
/// The plan for sending QSOs of the log at `log` through `pipeline`.
SendPlan sendPlan(const std::string &pipeline, const std::string &log);
/// Sends QSOs already logged (the Logbook's, from the log at `log`) through `pipeline`, as a QSO an application logs goes: its
/// steps on copies of them, then into its log (one the log has already is left out; nothing written when it is `log` itself),
/// its local logbooks and its accounts' outbox, each account sent them as its timing says and only those not yet sent there.
/// False, with `why`, when the plan refuses them or the log has no file.
bool sendLogged(const std::string &pipeline, const std::string &log, const std::vector<adif::FieldList> &qsos, std::string *why);

/// Capture's Start: a new session.
void sessionStarted();
/// Capture's Stop: the session ended, so destinations timed "end of session" are due.
void sessionEnded();
/// Sends a pipeline's account its waiting QSOs now, whatever its timing, within its service's rate; "" for either means all.
void sendNow(const std::string &pipeline, const std::string &account);
/// A stopped account tries again (its account was fixed).
void retry(const std::string &pipeline, const std::string &account);

/// What an account destination is doing, for the Sync page and Sync Activity.
enum class State {
    Idle,     ///< nothing waiting
    Waiting,  ///< QSOs waiting for their timing or the service's rate
    Sending,  ///< a request under way
    Held,     ///< QSOs waiting, held back by Offline Mode or a failure's backoff
    Stopped,  ///< the service refused the account, or none is set up: it needs attention
    Off       ///< the pipeline or the destination is switched off, or Sync doesn't send to this kind of account yet
};
/// An account destination of a pipeline, as status() reports it.
struct Status {
    std::string pipeline, account, name;           ///< the pipeline's id, the account's integration id, its name ("QRZ.com Logbook")
    State state = State::Idle;                     ///< what it is doing
    long long waiting = 0, sent = 0, dropped = 0;  ///< its QSOs in the outbox, by state
    std::string line;  ///< what it is doing in words: "3 waiting: as logged, next in 2 s", "Stopped: QRZ.com refused the key (AUTH)"
};
/// Each account destination of each pipeline, in order.
std::vector<Status> status();
/// An account's state in a word, as Settings' Sync page and Sync Activity both say it: Off, Needs attention (stopped), Sending,
/// "3 waiting", "12 sent" or Ready.
NSString *stateWord(const Status &st);
/// A pipeline's name, or "Logs" when it has none.
std::string pipelineName(const adif::sync::Pipeline &p);
/// One sentence on what a pipeline does, naming its sources, steps and destinations.
std::string summary(const adif::sync::Pipeline &p);

/// At NPPN_READY, after the local database: starts the clock that sends what is due every 5 seconds (QSOs left waiting from an
/// earlier run too), and marks in their logs the QSOs sent.
void startIfWanted();
/// At NPPN_BUFFERACTIVATED (through Capture): QSOs sent from a log that was in another tab are marked in it now.
void documentActivated();
/// At NPPN_SHUTDOWN: the clock stopped.
void shutdown();

}  // namespace syncengine
