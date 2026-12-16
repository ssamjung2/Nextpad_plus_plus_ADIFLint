// The QSO being logged, as New QSO hands it to the panels that show it (the Interactive Map, the Static Map, QSO Details): its
// fields, the lookup's grid for its call, where the contact is, and its details; and each QSO it logs.
#pragma once

#import <Foundation/Foundation.h>

#include "adif_place.h"

#include <map>
#include <string>
#include <utility>
#include <vector>

// Posted at once, on the thread that set it, each time one of them is set; currentqso::partOf says which.
extern NSString *const ADIFCurrentQsoChangedNotification;

// New QSO logged a QSO (posted at once, on the main thread, as New QSO is ready for the next contact): the shell takes it
// to the Map and, in the Operating Console, to the Log Table.
extern NSString *const ADIFQsoLoggedNotification;
extern NSString *const ADIFQsoLoggedCallsKey;   // userInfo: its CALL, each one's value in field order (NSArray of NSString)
extern NSString *const ADIFQsoLoggedRecordKey;  // its record number in the log (NSNumber, an int)
extern NSString *const ADIFQsoLoggedStartKey;   // where its record starts in the document (NSNumber, a size_t)

namespace currentqso {

enum class Part { Fields, LookupGrid, Details, Settled, Logged };
Part partOf(NSNotification *note);  // the part an ADIFCurrentQsoChangedNotification was posted for

const std::vector<std::pair<std::string, std::string>> &fields();
/// New QSO logged the QSO of fields() and hands nothing on until its next call: the log has that one now, and the panels that show
/// the contact keep it, marked as logged.
bool logged();
/// As it logs it, before ADIFQsoLoggedNotification says so; posts Part::Logged. The next setFields takes it back.
void setLogged();
/// `lookupFilled`: of these, the fields the lookup filled itself, with what it put there (place() tells them from yours).
void setFields(const std::vector<std::pair<std::string, std::string>> &fields, const std::map<std::string, std::string> &lookupFilled);
// The grid square the lookup found for a call (a callbook's; "" none), whether or not New QSO shows GRIDSQUARE.
const std::string &lookupGrid();
const std::string &lookupGridCall();
void setLookupGrid(const std::string &call, const std::string &grid);
/// The contact is meant as it stands, not being typed: its lookup has answered, or a field of New QSO's was left. Never at a key. Posts
/// Part::Settled each time; what follows acts then on what it shows as each key is typed (the Interactive Map moves to the contact).
/// `answerDue`: a callbook is still to answer for its call, and settles it again.
void settle(bool answerDue);
/// Whether CALL is the one that settled last, and not logged since; and whether its callbook is still to answer.
bool settled();
bool answerDue();
/// Where the contact is by what is known now (adif::contactPlace: the fields, the lookup's grid, POTA's list, a spot, the country):
/// every map of the contact shows it there. Worked out when asked, and kept nowhere. Main thread.
adif::ContactPlace place();
// What QSO Details shows of the contact being logged (New QSO works it out from its values, its
// lookup and the log: Panels/Qso/QsoLookup.mm): who it is and where, why it is worth having (adif::contactInterest), the
// lookup's facts, this QSO, and your QSOs with the call.
struct Details {
    std::string call, who, where;                            // "K9ABC", "Ann Smith", "Madison, WI · United States"
    std::vector<std::pair<int, std::string>> why;            // an adif::InterestKind and its text
    std::vector<std::pair<std::string, std::string>> facts;  // the lookup's: label, value
    std::string qso;                                         // "20m · 14.062 MHz · CW · 599 sent, 579 received"
    std::vector<std::string> history;                        // your QSOs with the call, newest first
    bool logged = false;                                     // the QSO just logged (currentqso::logged), not one being typed
};
const Details &details();
void setDetails(const Details &details);

}  // namespace currentqso
