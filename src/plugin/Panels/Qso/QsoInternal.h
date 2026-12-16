// What New QSO's two files share: its state and the calls only they make (Operating Aids read some of them: AidsInternal.h).
#pragma once

#import <Cocoa/Cocoa.h>

#import "Services/Lookup.h"
#import "Panels/Qso/NewQso.h"
#import "Panels/Qso/QsoPanel.h"
#import "Panels/Qso/QsoFieldsWindow.h"
#include "NppPluginInterfaceMac.h"
#include "adif_edit.h"
#include "adif_enrich.h"
#include "adif_facts.h"
#include "adif_lint.h"
#include "adif_profiles.h"

#include <cstdint>
#include <map>
#include <string>
#include <vector>

namespace newqso {

// New QSO's state: Panels/Qso/*.mm.
struct NewQsoState {
    std::string qsoTargetLine;  // what New QSO says it is logging to, for the layout's status bar
    adif::FieldList qsoSpotFields;          // New QSO's fields at its last check, for its spot boxes

    // New QSO window
    ADIFQsoPanel *qso = nil;
    ADIFQsoFieldsWindow *qsoFieldsPanel = nil;
    std::vector<adif::QsoField> qsoFields;  // the rows, with which ones carry over
    std::string qsoMode;                    // MODE at the last check, to follow mode changes
    int64_t qsoToken = 0;

    // New QSO's call lookup (country data, QRZ.com, HamQTH)
    struct {
        std::string call;                           // the call last looked up
        std::map<std::string, std::string> filled;  // fields the lookup filled, with what it put there
        adif::FieldMap callbook;                    // the callbook's data for `call`
        std::string service;                        // the callbook that answered ("QRZ.com"), "" none
        bool away = false;                          // a portable or park station: the callbook's place is its home
        std::string message;                        // the callbook's notice or error, for under the facts
        bool asking = false;                        // the callbook is asked for `call`, and hasn't answered
        std::string worked;                         // your QSOs with the call: this log's and the logs folder's (the check's)
        ADIFCallbookClient *client = nil;
        NSInteger clientSource = -1;
        int64_t token = 0;
    } lookup;
};
extern NewQsoState gNewQso;

// The last check of New QSO's values, for Operating Aids: whether it is a duplicate, what is missing.
struct QsoState {
    bool duplicate = false;
    std::vector<std::string> missing;
};
extern QsoState gQsoState;

// The lookup's last facts, for QSO Details (NewQso.mm; used by QsoLookup.mm).
struct DetailsLookup {
    std::string call, name, qth, state, country;
    std::vector<adif::LookupFact> facts;
};
extern DetailsLookup gDetailsLookup;

// NewQso.mm:
/// The QSO as the window holds it, handed to the panels that show it (Services/CurrentQso.h): its fields, and which of them the lookup
/// filled. After every change to them but a run of changes, which ends with it. Not while the QSO just logged is held.
void handOnFields();
/// The QSO just logged is still the one handed on, so the panels keep showing it: no call has been typed since.
bool holdingLogged();
// keepStation false: the station changed, so station fields come from it, not the window.
void loadQsoRows(NppHandle h, const adif::LintResult &r, bool keepValues, bool keepStation = true);

// QsoLookup.mm: a field's value in New QSO's window, trimmed (used by Operating Aids too).
std::string qsoValue(const char *name);
// QsoLookup.mm; used by NewQso.mm:
void showLookupInfo();
void scheduleLookup();
void runLookup();
/// The contact was logged: its lookup ends, so an answer still to come is dropped, and the next contact's lookup takes back nothing of it.
void forgetLookup();
/// A field of New QSO's left, or a spot put in it: the contact has settled (currentqso::settle), but for a callbook still to answer.
void settleQso();

}  // namespace newqso
