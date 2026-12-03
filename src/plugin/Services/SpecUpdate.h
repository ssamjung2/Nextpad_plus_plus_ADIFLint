// Newer ADIF versions (adif_spec_update.h): looked for on adif.org.uk once a week (unless switched off, offline or on a
// slow connection) and when Settings asks; one that is out is downloaded, read into the checks' tables, and checked
// against its own test QSOs. Kept in the plugin config folder (ADIF/NNN/), so later runs have it without the network.
//
// Settings:    adifCheckWeekly (its chore follows it), adifCheckedAt, adifUpdateNote.
// Identifiers: org.nextpad.adiflint.chore.adifcheck, the weekly look's chore (Foundation/Chores.h), asked each day.
// Threading:   the main thread, the chore's work too, but for a release's archive unpacked (ditto) on a global queue, its result back
//              on the main queue.
#pragma once

#import <Foundation/Foundation.h>

#include <string>

extern NSString *const ADIFSpecUpdateChangedNotification;  // a look finished, or a version was read (main queue)

namespace adifupdates {

void startIfWanted();                                     // NPPN_READY: a newer version kept from before; the weekly look, when due,
                                                          // and its chore while adifCheckWeekly is on
void shutdown();                                          // NPPN_SHUTDOWN: the chore stopped
void checkNow(void (^done)(BOOL ok, NSString *message));  // Settings' Check Now (main queue)
bool weekly();                                            // "adifCheckWeekly": on unless switched off
void setWeekly(bool on);
std::string status();                                     // what is known, in a sentence or two
bool checking();

}  // namespace adifupdates
