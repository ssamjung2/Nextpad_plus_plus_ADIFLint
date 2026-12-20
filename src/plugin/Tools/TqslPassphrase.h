// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The passphrase of a station profile's TQSL certificate (Settings → Station & Profiles, LoTW Uploads). Choosing a certificate
// whose key has a passphrase asks for it on a sheet, tests it against the certificate's own key (adif_tqsl.h) and keeps it in the
// Keychain by callsign (Services/Lookup.h), never in the profiles file. Upload to LoTW passes it to TQSL with -p. The one TQSL
// password 1.10 and earlier kept for every certificate is tried first: when it unlocks the certificate chosen, it becomes that
// certificate's passphrase without asking. The certificates to choose from are Services/TqslCertificates.h's.
//
// Hosting:     reached from Settings through adifhost::ensureTqslPassphrase (Foundation/PluginHost.h).
// Identifiers: tqslcert.prompt (the sheet), tqslcert.passphrase, tqslcert.problem, tqslcert.cancel, tqslcert.save.
#pragma once

#include "adif_tqsl.h"

@class NSWindow;

namespace tqslcert {

/// For a certificate chosen for a profile: when its key has a passphrase none saved unlocks, the TQSL password 1.10 and earlier
/// kept is tried, then the passphrase is asked for on a sheet over `parent` (a window of its own when `parent` isn't visible).
/// With `ask`, the sheet is shown even when no passphrase is needed, to enter another. `done` gets true when the certificate is
/// ready to sign with (the passphrase saved, none needed, or not testable here), false when the sheet was cancelled or given up
/// because this was called again while it showed. Main thread only; `done` runs on the main queue.
void ensurePassphrase(NSWindow *parent, const adif::TqslCertificate &c, bool ask, void (^done)(bool ready));

}  // namespace tqslcert
