// A station profile's TQSL certificate (Settings → Profiles, LoTW Uploads): TQSL's callsign
// certificates on this Mac to choose from, and the chosen one's passphrase. Choosing a certificate
// whose key has a passphrase asks for it on a sheet, tests it against the certificate's own key
// (adif_tqsl.h) and keeps it in the Keychain by callsign (Lookup.h), never in the profiles file.
// Upload to LoTW passes it to TQSL with -p.
//
// The one TQSL password Settings kept before each certificate had its own is tried first: when it
// unlocks the certificate chosen, it becomes that certificate's passphrase without asking.
#pragma once

#include "adif_tqsl.h"

#include <string>
#include <vector>

@class NSWindow;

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

// Chosen for a profile: when its key has a passphrase none saved unlocks (or `ask`, to enter
// another), the old TQSL password is tried, then the passphrase is asked for on a sheet over
// `parent`. `done` gets YES when the certificate is ready to sign with (the passphrase saved, none
// needed, or untestable), NO when the sheet was cancelled. Completion on the main queue.
void ensurePassphrase(NSWindow *parent, const adif::TqslCertificate &c, bool ask, void (^done)(bool ready));

bool tqslInstalled();
void openTqsl();  // TQSL, to request a certificate or load one (nothing when it isn't installed)

}  // namespace tqslcert
