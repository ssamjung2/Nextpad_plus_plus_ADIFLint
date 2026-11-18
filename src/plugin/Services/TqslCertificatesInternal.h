// What Services/TqslCertificates.mm shares with the passphrase sheet (Tools/TqslPassphrase.mm): a passphrase tested against a certificate's key.
#pragma once

#include "adif_tqsl.h"

@class NSString;

namespace tqslcert {

adif::TqslKeyCheck check(const adif::TqslCertificate &c, NSString *passphrase);

}  // namespace tqslcert
