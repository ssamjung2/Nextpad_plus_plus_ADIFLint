// Sync: the Logs pipelines Settings → Sync keeps (adif_sync.h, docs/SYNC_PLAN.md), run while Nextpad++ runs, whether
// or not a window shows them.
//
// A QSO an application logs (Capture hears it: Capture.h) goes to the pipelines that take that application's
// QSOs. Each runs its steps on it (Station fields, Country data), writes it into its log (the outbox: nothing goes to
// a service without being in a log), adds it to its local logbooks, and keeps it in the local database's outbox for each
// of its accounts. Each account is sent its QSOs when its timing says (as logged, at the end of a session, every N
// minutes, daily), at the rate its service allows, retried with backoff when the service is busy, and stopped when it
// refuses the account. A QSO sent is marked in its log (the service's upload status Y), at once when the log can be
// changed, else when its tab is next active. Only the QSOs a pipeline took in are sent, never a log's older ones; one the
// log already says was sent (Y) or must not be (N) isn't sent.
#pragma once

#import <Cocoa/Cocoa.h>

#include "adif_capture.h"
#include "adif_sync.h"

#include <string>
#include <vector>

extern NSString *const ADIFSyncChangedNotification;  // pipelines, or what a destination is doing, changed (main queue)

namespace syncengine {

// The pipelines, as Settings → Sync keeps them (ADIFLint.ini).
std::vector<adif::sync::Pipeline> pipelines();
void setPipelines(const std::vector<adif::sync::Pipeline> &list);  // saved; a removed one's outbox is forgotten

// The accounts a pipeline can send to in this version, by their integration ids.
std::vector<std::string> accountsSupported();
bool accountSupported(const std::string &integration);

// Sync Activity asks for each QSO an application sent: a copy for each pipeline (switched on) that takes that
// application's QSOs, its steps run and its pipeline and log set; the QSO as it came when no pipeline takes it.
std::vector<adif::CapturedQso> assign(const adif::CapturedQso &q);
// Sync Activity tells: these QSOs were added to `log` for `pipeline`. They go to its local logbooks and its accounts'
// outbox.
void written(const std::string &pipeline, const std::string &log, const std::vector<adif::FieldList> &qsos);

void sessionStarted();     // Start: a new session
void sessionEnded();       // Stop: "End of session" destinations are due
void sendNow(const std::string &pipeline, const std::string &account);  // its waiting QSOs now, within the service's limit; "" all
void retry(const std::string &pipeline, const std::string &account);    // a stopped one tries again (its account was fixed)

// What each account destination is doing, for the Sync page and Sync Activity.
enum class State { Idle, Waiting, Sending, Held, Stopped, Off };
struct Status {
    std::string pipeline, account, name;  // name: "QRZ.com Logbook"
    State state = State::Idle;
    long long waiting = 0, sent = 0, dropped = 0;
    std::string line;  // "3 waiting: as logged, next in 2 s", "Stopped: QRZ.com refused the key (AUTH)"
};
std::vector<Status> status();
/// An account's state in a word, as Settings' Sync page and Sync Activity both say it: Off, Needs attention (stopped), Sending,
/// "3 waiting", "12 sent" or Ready.
NSString *stateWord(const Status &st);
std::string pipelineName(const adif::sync::Pipeline &p);  // its name, or "Logs" when it has none
std::string summary(const adif::sync::Pipeline &p);       // one sentence on what it does

void startIfWanted();      // NPPN_READY: the clock, and anything left waiting from before
void documentActivated();  // NPPN_BUFFERACTIVATED: QSOs sent from a log that was in another tab are marked in it now
void shutdown();           // NPPN_SHUTDOWN

}  // namespace syncengine
