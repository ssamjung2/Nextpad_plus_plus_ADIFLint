// Upload to QRZ.com Logbook, LoTW (through TQSL), Club Log, eQSL, World Radio League, HRDLog.net,
// HamQTH, eQSL.info, ClubsOTA and Wavelog. Each
// window lists the QSOs it would send and sends nothing until Upload is
// pressed; afterwards the uploaded records get the service's ADIF status and
// date fields (one undo step). The ADIF work is in src/core/adif_upload, the
// HTTPS requests in Lookup.mm.
//
// Threading: the main thread, but for TQSL's output read and its exit waited for on a global queue, the result back on the main
//            queue.
#pragma once

#include "adif_upload.h"

#include <string>
#include <vector>

namespace uploads {

void cmdUploadQrz();
void cmdUploadLotw();
void cmdUploadClubLog();
void cmdUploadEqsl();
void cmdUploadWrl();
void cmdUploadHrdlog();
void cmdUploadHamqth();
void cmdUploadEqslInfo();
void cmdUploadClubsota();
void cmdUploadWavelog();
void cmdUploadDxqso();
void cmdUploadQrzcq();
// Uploads & Confirmations: each service's QSOs to upload, uploaded and confirmed, with Upload and Download.
void cmdUploadsAndConfirmations();
// A download from a site finished (adif::ImportSite as int): Uploads & Confirmations shows when.
void downloaded(int site);

// The active document changed or another became active.
void documentChanged();

/// Whether the service's account is saved and on (Settings): what its uploads sign in with, and LoTW's downloads (its uploads sign
/// with TQSL). Not a test on the words that say so, which another language words differently.
bool hasAccount(adif::UploadService s);

/// Nextpad++ quits: TQSL, if it is signing, is ended (with what it started), and the file it was given removed. A run's marks
/// can't be written any more.
void shutdown();

}  // namespace uploads
