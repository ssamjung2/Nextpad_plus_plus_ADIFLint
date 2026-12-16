// Settings → Applications, as the plugin keeps it: the programs added (adif_applications.h's instances, in
// ADIFLint.ini), what each is doing now (Monitor and Radio say), and the radio they choose for New QSO. Saving the list
// restarts Monitor's listeners when it is running. Foundation only; the page is Settings/Pages/ApplicationsPage.mm.
#pragma once

#import <Foundation/Foundation.h>

#include "adif_applications.h"

#include <string>
#include <vector>

extern NSString *const ADIFApplicationsChangedNotification;  // the list, or what one is doing, changed (main queue)

namespace applications {

const std::vector<adif::apps::Instance> &instances();  // read once (Monitor's settings of earlier versions moved), then kept
const adif::apps::Instance *instance(const std::string &id);
// Kept, then: the radio New QSO follows is chosen from them (rigctld switched on, else N1MM Logger+'s or MacLoggerDX's
// with New QSO follows its radio ticked, else none), and Monitor listens again as they say when it is running.
void setInstances(const std::vector<adif::apps::Instance> &list);
int testBase();  // ADIFLINT_TEST_PORTS: the tests' ports (0 none)
std::string wsjtxLogPath();  // WSJT-X's own log (Capture.h)

// What one is doing, for its card.
enum State { kOff, kStopped, kListening, kHearing, kProblem };
struct Status {
    State state = kOff;
    std::string line;       // "Listening on 127.0.0.1:2237", "port 2237 is in use by another program"...
    double lastHeard = 0;   // CFAbsoluteTime of its last message; 0 none yet
    size_t messages = 0;    // QSOs and reports it has sent since Monitor started
};
Status status(const std::string &id);  // Hearing while it was heard in the last minute
/// Its state in a word, as Settings' card and Sync Activity's source both say it: Off (switched off), Ready (on, Sync Activity
/// stopped), Listening, Hearing or Needs attention. rigctld's card says the radio's state instead.
NSString *stateWord(const adif::apps::Instance &i);
void setStatus(const std::string &id, State state, const std::string &line);  // Monitor and Radio
void heard(const std::string &id);  // a message from it arrived
void clearStatus();                  // Monitor stopped or restarted: every count from nothing

}  // namespace applications
