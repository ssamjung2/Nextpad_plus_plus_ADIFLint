// Upload to QRZ.com Logbook, LoTW (through TQSL), Club Log, eQSL, World Radio League, HRDLog.net,
// HamQTH, eQSL.info, ClubsOTA and Wavelog. Each
// window lists the QSOs it would send and sends nothing until Upload is
// pressed; afterwards the uploaded records get the service's ADIF status and
// date fields (one undo step). The ADIF work is in src/core/adif_upload, the
// HTTPS requests in Lookup.mm.
#pragma once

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
// Uploads & Confirmations (was QSL Sync): each service's QSOs to upload, uploaded and confirmed, with Upload and Download.
void cmdQslSync();
// A download from a site finished (adif::ImportSite as int): QSL Sync shows when.
void downloaded(int site);

// The active document changed or another became active.
void documentChanged();

// TQSL's folder, the one holding its certificates (certs/user): $TQSLDIR, else ~/.tqsl, else
// the older Application Support folder; "" when none has them.
std::string tqslFolder();
// The TQSL application, or "" when it is not installed (Settings can name it).
std::string tqslApplication();
// TQSL's Station Locations (station_data in its folder), by name, for a profile to choose from.
std::vector<std::string> tqslLocationNames();

}  // namespace uploads
