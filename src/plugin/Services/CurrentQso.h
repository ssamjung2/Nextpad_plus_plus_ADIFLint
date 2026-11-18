// The QSO being logged, as New QSO hands it to the panels that show it (the Static Map, QSO Details): its fields, the lookup's grid for its call, and its details; and each QSO it logs.
#pragma once

#import <Foundation/Foundation.h>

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

enum class Part { Fields, LookupGrid, Details };
Part partOf(NSNotification *note);  // the part an ADIFCurrentQsoChangedNotification was posted for

const std::vector<std::pair<std::string, std::string>> &fields();
void setFields(const std::vector<std::pair<std::string, std::string>> &fields);
// The grid square the lookup found for a call (a callbook's; "" none): the Static Map places the
// contact there while New QSO has no GRIDSQUARE of its own.
const std::string &lookupGrid();
const std::string &lookupGridCall();
void setLookupGrid(const std::string &call, const std::string &grid);
// What QSO Details shows of the contact being logged (New QSO works it out from its values, its
// lookup and the log: Panels/Qso/QsoLookup.mm): who it is and where, why it is worth having (adif::contactInterest), the
// lookup's facts, this QSO, and your QSOs with the call.
struct Details {
    std::string call, who, where;                            // "K9ABC", "Ann Smith", "Madison, WI · United States"
    std::vector<std::pair<int, std::string>> why;            // an adif::InterestKind and its text
    std::vector<std::pair<std::string, std::string>> facts;  // the lookup's: label, value
    std::string qso;                                         // "20m · 14.062 MHz · CW · 599 sent, 579 received"
    std::vector<std::string> history;                        // your QSOs with the call, newest first
};
const Details &details();
void setDetails(const Details &details);

}  // namespace currentqso
