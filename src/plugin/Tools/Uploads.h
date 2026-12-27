// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// Upload to QRZ.com Logbook, LoTW (through TQSL), Club Log, eQSL, World Radio League, HRDLog.net, HamQTH, eQSL.info, ClubsOTA,
// Wavelog, DxQSO and QRZCQ, a task window each, and Uploads & Confirmations, every service at a glance. Each window lists the QSOs
// it would send and sends nothing until Upload is pressed; then the records the service took get its ADIF status and date fields
// (one undo step). The ADIF work is in src/core/adif_upload.h and adif_services.h.
//
// Settings:    tqslPath, tqslLocation, tqslCall, tqslLocation.<profile>, tqslCall.<profile>, clublogCall, eqslNickname,
//              wavelogStation, qrzcqLastUpload, lastDownloadLoTW, …QRZ, …EQSL, …EqslInfo, …Dxqso (stored keys: never renamed).
// Identifiers: upload.<service>.window and uploads.window (frames kept under them), lotw.location, lotw.certificate, wavelog.station.
// Network:     the ticked QSOs to the chosen service (Services/Lookup.h's requests, through Foundation/Network.h); LoTW's by TQSL.
// Threading:   the main thread, but for TQSL's output read and its exit waited for on a global queue, the result back on the main queue.
#pragma once

#include "adif_tools.h"
#include "adif_upload.h"

#include <string>
#include <vector>

namespace uploads {

/// Opens Upload to QRZ.com Logbook (one QSO a request, three at a time), listing the active log's QSOs to send.
void cmdUploadQrz();
/// Opens Upload to LoTW (TQSL): TQSL signs the QSOs with a Station Location and certificate and uploads them itself.
void cmdUploadLotw();
/// Opens Upload to Club Log (its REST API, up to 100 QSOs a request), into the log of the callsign entered.
void cmdUploadClubLog();
/// Opens Upload to eQSL (one QSO a request), with an optional QTH Nickname.
void cmdUploadEqsl();
/// Opens Upload to World Radio League: the QSOs as one file, imported there, watched until the import ends.
void cmdUploadWrl();
/// Opens Upload to HRDLog.net (one QSO a request).
void cmdUploadHrdlog();
/// Opens Upload to HamQTH (one QSO a request).
void cmdUploadHamqth();
/// Opens Upload to eQSL.info (not eQSL.cc): imports of up to 100 QSOs.
void cmdUploadEqslInfo();
/// Opens Upload to ClubsOTA: one activation log per park activated.
void cmdUploadClubsota();
/// Opens Upload to Wavelog (one QSO a request), into the station location chosen.
void cmdUploadWavelog();
/// Opens Upload to DxQSO: uploads of up to 500 QSOs, with the station and vendor tokens.
void cmdUploadDxqso();
/// Opens Upload to QRZCQ: the QSOs as one file, at most once a minute.
void cmdUploadQrzcq();
/// Opens Upload to `s` for `records` only, the active log's QSOs the Logbook chose (else showed): found in the log at each plan, so
/// a refresh in between doesn't lose them; those already sent listed only with "Also list QSOs already sent". Another log, or the
/// window opened from the menu, lets them go. While a run is going, it only brings the window forward.
void openUploadFor(adif::UploadService s, const std::vector<adif::Record> &records);
/// Opens Uploads & Confirmations: each service's QSOs to upload, uploaded and confirmed, with Upload and Download.
void cmdUploadsAndConfirmations();
/// A download from a site finished (`site` is an adif::ImportSite as int): kept as the site's last download, which Uploads &
/// Confirmations shows.
void downloaded(int site);

/// The active document changed or another became active: 0.3 s later (a run of changes makes one refresh), each upload window
/// showing, neither running nor showing a run's results, lists its QSOs again, and Uploads & Confirmations, if showing, counts again.
void documentChanged();

/// Whether the service's account is saved and on (Settings): what its uploads sign in with, and LoTW's downloads (its uploads sign
/// with TQSL). Not a test on the words that say so, which another language words differently.
bool hasAccount(adif::UploadService s);

/// Nextpad++ quits: TQSL, if it is signing, is ended (NSTask's terminate, a SIGTERM) and the file it was given removed. A run's
/// marks can't be written any more.
void shutdown();

}  // namespace uploads
