// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// What Services/TqslCertificates.mm shares with the passphrase sheet (Tools/TqslPassphrase.mm): a passphrase tested against a
// certificate's key.
#pragma once

#include "adif_tqsl.h"

@class NSString;

namespace tqslcert {

/// Tests a passphrase (nil as none) against the key of a certificate's callsign, from keys/ in TQSL's folder.
adif::TqslKeyCheck check(const adif::TqslCertificate &c, NSString *passphrase);

}  // namespace tqslcert
