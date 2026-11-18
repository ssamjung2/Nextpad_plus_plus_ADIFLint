// The QSO being logged: see CurrentQso.h.
#import "Services/CurrentQso.h"

NSString *const ADIFCurrentQsoChangedNotification = @"ADIFCurrentQsoChanged";
NSString *const ADIFQsoLoggedNotification = @"ADIFQsoLogged";
NSString *const ADIFQsoLoggedCallsKey = @"calls";
NSString *const ADIFQsoLoggedRecordKey = @"record";
NSString *const ADIFQsoLoggedStartKey = @"start";

namespace {

NSString *const kPartKey = @"part";

std::vector<std::pair<std::string, std::string>> gQsoFields;
std::string gLookupGrid, gLookupGridCall;  // the lookup's grid square for a call (setLookupGrid)
currentqso::Details gQsoDetails;  // what QSO Details shows, kept for when it opens

void changed(currentqso::Part part) {
    [NSNotificationCenter.defaultCenter postNotificationName:ADIFCurrentQsoChangedNotification object:nil userInfo:@{kPartKey : @((int)part)}];
}

}  // namespace

namespace currentqso {

Part partOf(NSNotification *note) { return (Part)[note.userInfo[kPartKey] intValue]; }

const std::vector<std::pair<std::string, std::string>> &fields() { return gQsoFields; }

void setFields(const std::vector<std::pair<std::string, std::string>> &fields) {
    gQsoFields = fields;
    changed(Part::Fields);
}

const std::string &lookupGrid() { return gLookupGrid; }

const std::string &lookupGridCall() { return gLookupGridCall; }

void setLookupGrid(const std::string &call, const std::string &grid) {
    gLookupGridCall = call, gLookupGrid = grid;
    changed(Part::LookupGrid);
}

const Details &details() { return gQsoDetails; }

void setDetails(const Details &details) {
    gQsoDetails = details;
    changed(Part::Details);
}

}  // namespace currentqso
