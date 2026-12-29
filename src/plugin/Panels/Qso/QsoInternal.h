// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// What New QSO's files share (NewQso.mm, QsoLookup.mm, QsoEdit.mm): its state, and the calls only they make. Operating Aids read some of it
// (AidsInternal.h). The other folders use NewQso.h.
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

#include "adif_needs.h"

#include <cstdint>
#include <map>
#include <string>
#include <vector>

namespace newqso {

/// New QSO's state, one for the plugin (gNewQso).
struct NewQsoState {
    /// What New QSO says it is logging to, for the console's status line.
    std::string qsoTargetLine;
    /// New QSO's fields at its last check, for its spot boxes when the cluster or the accounts change.
    adif::FieldList qsoSpotFields;

    /// The panel's view; nil until New QSO is first opened.
    ADIFQsoPanel *qso = nil;
    /// The New QSO Fields window; nil until Fields... is first pressed.
    ADIFQsoFieldsWindow *qsoFieldsPanel = nil;
    /// The rows, with which ones carry over to the next contact.
    std::vector<adif::QsoField> qsoFields;
    /// MODE at the last check, to follow a change of mode (SUBMODE's list, the default reports).
    std::string qsoMode;
    /// Counts the checks scheduled: a check runs only when no later one was scheduled, nor a QSO logged.
    int64_t qsoToken = 0;
    /// The document the last QSO was logged in (adifhost::buffer()): the panels hold that QSO only while it is the active log.
    intptr_t loggedBuffer = 0;
    /// The call a spot filled New QSO with (useSpot), as adif::lookupCall gives it: Elmer is Hunting while CALL is still it. "" none.
    std::string spotCall;

    /// New QSO's call lookup (the country data, QRZ.com, HamQTH).
    struct {
        std::string call;                           ///< The call last looked up.
        std::map<std::string, std::string> filled;  ///< The fields the lookup filled, with what it put there.
        adif::FieldMap callbook;                    ///< The callbook's data for `call`.
        std::string service;                        ///< The callbook that answered ("QRZ.com"); "" none.
        bool away = false;                          ///< A portable or park station: the callbook's place is its home.
        std::string message;                        ///< The callbook's notice or error, shown under Look up.
        bool asking = false;                        ///< The callbook is asked for `call`, and hasn't answered.
        std::string worked;                         ///< Your QSOs with the call: this log's and the logs folder's (the check's).
        ADIFCallbookClient *client = nil;           ///< The callbook's client, kept between lookups; nil after a fatal error.
        NSInteger clientSource = -1;                ///< The source the client is for (2 QRZ.com, 3 HamQTH); -1 none.
        int64_t token = 0;                          ///< Counts the lookups scheduled: one runs only when no later one was.
    } lookup;
};
/// New QSO's state (NewQso.mm).
extern NewQsoState gNewQso;

/// The last check of New QSO's values, for Operating Aids.
struct QsoState {
    bool duplicate = false;            ///< The contact is in the log already (or in the contest, under its rule).
    std::vector<std::string> missing;  ///< The required fields still empty.
};
/// The last check of New QSO's values (NewQso.mm).
extern QsoState gQsoState;

/// The lookup's last facts, for QSO Details.
struct DetailsLookup {
    /// The call they are for, and its operator's name, QTH, state and country.
    std::string call, name, qth, state, country;
    /// The lookup's facts, as New QSO shows them.
    std::vector<adif::LookupFact> facts;
};
/// The lookup's last facts (NewQso.mm), written and read by QsoLookup.mm.
extern DetailsLookup gDetailsLookup;

/// The QSO as the window holds it, handed to the panels that show it (Services/CurrentQso.h): its fields, and which of them the lookup
/// filled. After every change to them but a run of changes, which ends with it. Not while the QSO just logged is held.
void handOnFields();
/// The fields checked now, not after a pause as scheduleQsoCheck does: the summary then said over it stays (the edit's end).
void checkQsoNow();
/// The QSO just logged is still the one handed on, so the panels keep showing it: no call has been typed after it, nor another log
/// made active (documentActivated).
bool holdingLogged();
/// Makes New QSO's rows again from the field list (or the log's own fields) and shows them, making the panel the first time.
/// `keepValues`: what is typed into fields that stay is kept. `keepStation` false: the station changed, so the station fields come
/// from it, not from what is typed.
void loadQsoRows(NppHandle h, const adif::LintResult &r, bool keepValues, bool keepStation = true);

/// A field's value in New QSO's window, without spaces or tabs round it; Operating Aids read it too.
std::string qsoValue(const char *name);
/// What the lookup says, under Look up, and its facts for QSO Details; DISTANCE filled when asked for. Then the aids, as at a pause.
void showLookupInfo();
/// Why the contact being typed is worth having (adif::contactInterest, against the active log): QSO Details' reasons, and the line
/// under the call. Empty with no call.
std::vector<adif::Interest> contactReasons();
/// Looks CALL up a moment after the last change (a later call replaces it).
void scheduleLookup();
/// Looks CALL up unless it was looked up last: takes back what the last lookup filled and you haven't changed, fills the country
/// data's fields, then asks the callbook chosen.
void runLookup();
/// The contact was logged: its lookup ends, so an answer still to come is dropped, and the next contact's lookup takes back nothing of it.
void forgetLookup();
/// A field of New QSO's left, or a spot put in it: the contact has settled (currentqso::settle), but for a callbook still to answer.
void settleQso();

/// Save Changes while a logged QSO is edited (Log QSO's button and key then): the fields changed written into its record, as it
/// is in the active log now, as one undo step; refused, saying why, when it went or changed. False when nothing was written.
bool saveEdit();
/// The edit ends: what was typed before comes back in the rows (QsoEdit.mm). Cancel, a save, another log.
void endEdit();
/// Cancel: the edit ends, the record as it was, and the summary says so.
void cancelEdit();
/// Another log made active while a logged QSO is edited: the edit ends (its record is in the log left), saying so.
void endEditOnAnotherLog();

}  // namespace newqso
