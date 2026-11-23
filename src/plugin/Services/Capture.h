// Capture: QSOs other programs log, captured as they announce them on this Mac
// (WSJT-X, JTDX and JS8Call over UDP; plain ADIF over UDP from WSJT-X's secondary
// server, Log4OM, fldigi or HRD's QSO forwarding; N1MM Logger+ XML; GridTracker's
// DXKeeper and HRD log commands over TCP) or appended to a log file they keep, and
// added to the log you choose. What it listens to is Settings → Applications
// (Applications.h): a listener for each protocol and port they need. It only listens:
// it never sends anything.
//
// Threading: the main queue, all of it: each socket's, timer's and watched file's dispatch source runs there, so the listeners, the
//            rows and the QSOs waiting for their log (a file, ADIFLint-queue.adi) are the main thread's.
#pragma once

#import <Foundation/Foundation.h>

#include "adif_capture.h"

#include <deque>
#include <string>
#include <vector>

namespace capture {

void startIfWanted();        // NPPN_READY: start when "Start when Nextpad++ starts" is on
bool running();              // listening
void start();                // Start (Sync Activity's, or the Sync page's): listen, a new Sync session
void stop();                 // Stop: Sync's "End of session" accounts are sent what waits
// QSOs Sync took from a local log file, for another log (each QSO's pipeline and log set): written as captured ones are,
// listed in the panel, and queued while that log is open in another tab.
void take(std::vector<adif::CapturedQso> qsos);
void documentActivated();    // NPPN_BUFFERACTIVATED: queued QSOs go into the chosen log once it's active
void shutdown();             // NPPN_SHUTDOWN: close every socket and file watch
void applicationsChanged();  // Settings → Applications changed: listen again as they say, when running
std::string wsjtxLogPath();  // WSJT-X's own log, wsjtx_log.adi

// For what shows it (the Sync Activity panel): the engine names no window. The panel reads the rows and the state here,
// does its buttons' work through these calls, and gives a block that refresh() calls, at once, after every change.
struct Row {
    std::string when, source, call, date, time, band, mode, result;
    int severity = -1;
    adif::CapturedQso qso;
    bool queued = false;
    std::string log;  // where it went
    int record = 0;
    std::string app;  // the application it came from (Settings → Applications)
};
struct ListenerStatus {
    std::string status;  // what it listens on ("WSJT-X 2237"), or why it can't
    int severity = -1;   // 2 when it can't
};
void onChange(void (^block)(void));           // the one block: set when the panel makes its window, none until then
void refresh();                               // each application's status for Settings (Applications.h), then the block
const std::deque<Row> &rows();                // newest first
void clearRows();                             // Clear List
std::vector<ListenerStatus> listenerStatus();  // each listener's, for the headline
std::vector<std::string> watchStatus();       // each watched file's: its name, or what it waits for
std::string target();                         // the log captured QSOs go into ("" none chosen)
std::vector<std::string> watchedFiles();      // the files the applications watch: none can be the target
size_t queuedCount();                         // QSOs waiting for their log
void flush();                                 // the queue into its logs, those that can be written now
const std::string &note();                    // the last thing that happened, for the status line
int noteSeverity();
void setNote(const std::string &text, int severity);
void clearNote();                             // its text only

}  // namespace capture
