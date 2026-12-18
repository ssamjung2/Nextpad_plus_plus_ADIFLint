// The radio, as another program on this Mac reports it, read-only: Hamlib's rigctld (asked once a second for the
// frequency, mode and PTT over TCP), or the reports MacLoggerDX and N1MM Logger+ broadcast, which Sync Activity hears.
// New QSO can follow it: when the radio's frequency or mode changes, FREQ, BAND, MODE and SUBMODE take the new ones.
// Nothing is ever sent to the radio: only rigctld's get commands (adif_apps.h).
//
// Threading: called on the main thread, where the state and status are kept; rigctld is asked on a serial queue of its own
//            (ADIFLint.radio), which holds only its socket and hands each answer back on the main queue.
#pragma once

#import <Foundation/Foundation.h>

#include "adif_apps.h"

#include <string>

extern NSString *const ADIFRadioChangedNotification;  // the state or the status changed (main queue)

namespace radio {

enum Source { kOff, kRigctld, kMacLogger, kN1mm };
Source source();
void setSource(Source s);  // starts or stops the rigctld link at once
std::string rigctldAddress();  // "127.0.0.1:4532" by default
void setRigctldAddress(const std::string &hostPort);
bool follow();  // New QSO follows the radio (on by default)
void setFollow(bool on);

// The last state heard (any() false when nothing yet), and a line saying what it is or why there is none.
const adif::RadioState &state();
std::string status();
int statusSeverity();  // -1 fine, 1 waiting, 2 a problem

// A report Sync Activity heard: used when it is the chosen source.
void reported(Source from, const adif::RadioState &s);

void startIfWanted();  // NPPN_READY
void shutdown();       // NPPN_SHUTDOWN

}  // namespace radio
