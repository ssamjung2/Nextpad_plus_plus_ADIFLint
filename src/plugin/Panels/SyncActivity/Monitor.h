// Monitor: QSOs other programs log, captured as they announce them on this Mac
// (WSJT-X, JTDX and JS8Call over UDP; plain ADIF over UDP from WSJT-X's secondary
// server, Log4OM, fldigi or HRD's QSO forwarding; N1MM Logger+ XML; GridTracker's
// DXKeeper and HRD log commands over TCP) or appended to a log file they keep, and
// added to the log you choose. What it listens to is Settings → Applications
// (Applications.h): a listener for each protocol and port they need. It only listens:
// it never sends anything.
#pragma once

#import <Cocoa/Cocoa.h>

#include "adif_capture.h"

#include <string>
#include <vector>

namespace monitor {

void cmdMonitor();           // Sync Activity: the panel (its own window, or a frame of the Operating Console)
bool shown();                // it shows, docked or not
void closePanel();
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

}  // namespace monitor
