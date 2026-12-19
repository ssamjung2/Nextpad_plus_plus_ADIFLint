// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The QSO being logged: see CurrentQso.h. Its parts: what New QSO handed on last, and where the contact is.
#import "Services/CurrentQso.h"

#import "Foundation/MainThread.h"
#import "Services/Country.h"
#import "Services/Opportunities.h"
#import "Services/PotaParks.h"

NSString *const ADIFCurrentQsoChangedNotification = @"ADIFCurrentQsoChanged";
NSString *const ADIFQsoLoggedNotification = @"ADIFQsoLogged";
NSString *const ADIFQsoLoggedCallsKey = @"calls";
NSString *const ADIFQsoLoggedRecordKey = @"record";
NSString *const ADIFQsoLoggedStartKey = @"start";

namespace {

NSString *const kPartKey = @"part";

std::vector<std::pair<std::string, std::string>> gQsoFields;
std::map<std::string, std::string> gLookupFilled;  // of them, those the lookup filled (setFields)
std::string gLookupGrid, gLookupGridCall;          // the lookup's grid square for a call (setLookupGrid)
bool gQsoLogged = false;                           // gQsoFields are a QSO's that was logged since (setLogged)
std::string gSettledCall;                          // CALL as it last settled (settle), "" none since the last QSO logged
bool gAnswerDue = false;                           // its callbook is still to answer
currentqso::Details gQsoDetails;  // what QSO Details shows, kept for when it opens

void changed(currentqso::Part part) {
    [NSNotificationCenter.defaultCenter postNotificationName:ADIFCurrentQsoChangedNotification object:nil userInfo:@{kPartKey : @((int)part)}];
}

// CALL as New QSO handed it on last.
std::string callNow() {
    for (const auto &f : gQsoFields)
        if (f.first == "CALL") return f.second;
    return "";
}

}  // namespace

namespace currentqso {

Part partOf(NSNotification *note) { return (Part)[note.userInfo[kPartKey] intValue]; }

const std::vector<std::pair<std::string, std::string>> &fields() { return gQsoFields; }

void setFields(const std::vector<std::pair<std::string, std::string>> &fields, const std::map<std::string, std::string> &lookupFilled) {
    gQsoFields = fields, gLookupFilled = lookupFilled, gQsoLogged = false;
    changed(Part::Fields);
}

bool logged() { return gQsoLogged; }

void setLogged() {
    gQsoLogged = true, gSettledCall.clear();
    changed(Part::Logged);
}

void settle(bool answerDue) {
    ADIF_ASSERT_MAIN("the contact in New QSO settled");
    gSettledCall = callNow(), gAnswerDue = answerDue;
    changed(Part::Settled);
}

bool settled() { return !gSettledCall.empty() && !gQsoLogged && callNow() == gSettledCall; }

bool answerDue() { return settled() && gAnswerDue; }

void setLookupGrid(const std::string &call, const std::string &grid) {
    gLookupGridCall = call, gLookupGrid = grid;
    changed(Part::LookupGrid);
}

adif::ContactPlace place() {
    ADIF_ASSERT_MAIN("where the contact in New QSO is (currentqso::place)");
    adif::ContactKnown known;
    known.fields = gQsoFields;
    known.lookup.call = gLookupGridCall, known.lookup.filled = gLookupFilled, known.lookup.grid = gLookupGrid;
    known.spot.placed = opportunities::spotPlaceFor(callNow(), &known.spot.lat, &known.spot.lon, &known.spot.grid);
    known.parks = &ADIFPotaParks(), known.countries = &ADIFCountries();
    return adif::contactPlace(known);
}

const Details &details() { return gQsoDetails; }

void setDetails(const Details &details) {
    gQsoDetails = details;
    changed(Part::Details);
}

}  // namespace currentqso
