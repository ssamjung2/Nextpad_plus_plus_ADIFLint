// TQSL's callsign certificates on this Mac, for a station profile to choose from, and what each one's key needs now.
#pragma once

#include "adif_tqsl.h"

#include <string>
#include <vector>

namespace tqslcert {

// TQSL's callsign certificates (certs/user in its folder), by callsign, the newest of each first.
std::vector<adif::TqslCertificate> certificates();
// As a profile's popup lists it: "W9CLB (serial 4242)", "W9CLB (serial 4242, expired)".
std::string title(const adif::TqslCertificate &c);
bool expired(const adif::TqslCertificate &c);
// Its entity, QSO dates and validity: "291 UNITED STATES OF AMERICA, QSOs from 2015-01-01, valid until 2027-01-01".
std::string details(const adif::TqslCertificate &c);

// What its key needs now, with the passphrase saved for its callsign.
enum class State {
    Ready,            // the saved passphrase unlocks it
    NoPassphrase,     // its key has none: TQSL signs without asking
    NeedsPassphrase,  // its key has one, and none saved unlocks it
    NoKey,            // this Mac has no key for it: TQSL signs with it only where it was requested
    Untestable,       // its key is in a form that can't be tested
};
State state(const adif::TqslCertificate &c);
std::string describe(State s, const adif::TqslCertificate &c);  // a line for the profile, under the popup

bool tqslInstalled();
void openTqsl();  // TQSL, to request a certificate or load one (nothing when it isn't installed)

}  // namespace tqslcert
