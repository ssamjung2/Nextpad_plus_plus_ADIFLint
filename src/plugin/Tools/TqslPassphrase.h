// A station profile's TQSL certificate (Settings → Station & Profiles, LoTW Uploads): TQSL's callsign
// certificates on this Mac to choose from, and the chosen one's passphrase. Choosing a certificate
// whose key has a passphrase asks for it on a sheet, tests it against the certificate's own key
// (adif_tqsl.h) and keeps it in the Keychain by callsign (Lookup.h), never in the profiles file.
// Upload to LoTW passes it to TQSL with -p.
//
// The one TQSL password Settings kept before each certificate had its own is tried first: when it
// unlocks the certificate chosen, it becomes that certificate's passphrase without asking.
#pragma once

#include "adif_tqsl.h"

@class NSWindow;

namespace tqslcert {

// Chosen for a profile: when its key has a passphrase none saved unlocks (or `ask`, to enter
// another), the old TQSL password is tried, then the passphrase is asked for on a sheet over
// `parent`. `done` gets YES when the certificate is ready to sign with (the passphrase saved, none
// needed, or untestable), NO when the sheet was cancelled. Completion on the main queue.
void ensurePassphrase(NSWindow *parent, const adif::TqslCertificate &c, bool ask, void (^done)(bool ready));

}  // namespace tqslcert
