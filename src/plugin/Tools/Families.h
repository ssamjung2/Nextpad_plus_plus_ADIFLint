// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The families of task windows: Import (LoTW, QRZ.com Logbook, eQSL, eQSL.info, DxQSO, a CSV file, WSJT-X's log), Export
// (activation logs, CSV, Cabrillo, QSL labels) and Upload (the services of Tools/Uploads.h). A popup at the top of each
// member's window switches to a sibling, which opens where this one was. The Import... and Export... menu items open their
// family's member chosen last; the uploads open from Uploads & Confirmations.
//
// Settings:    importLast, exportLast, uploadLast (stored keys: never renamed).
// Identifiers: family.popup (each member's popup).
#pragma once

#import <Cocoa/Cocoa.h>

namespace families {

/// A family of task windows.
enum Family { kImport, kExport, kUpload };

/// The Import family's members, in the popup's order: the sites first, in adif::ImportSite's order.
enum { kImportLotw, kImportQrzLogbook, kImportEqsl, kImportEqslInfo, kImportDxqso, kImportCsv, kImportWsjtx };
/// The Export family's members, in the popup's order.
enum { kExportActivations, kExportCsv, kExportCabrillo, kExportLabels };
/// The Upload family's members, in the popup's order, which is adif::UploadService's.
enum { kUploadQrz, kUploadLotw, kUploadClubLog, kUploadEqsl, kUploadWrl, kUploadHrdlog, kUploadHamqth, kUploadEqslInfo, kUploadClubsota,
       kUploadWavelog, kUploadDxqso, kUploadQrzcq };

/// The popup for the first option row of a family's window, showing `current` (this window's member). Choosing another
/// member opens its window in this one's place (Windowing/WindowFrames.h's takePlace) and hides this one; the choice is kept
/// for the menu item, but for WSJT-X's log, whose window (Compare and Merge Logs) has no popup.
NSPopUpButton *popup(Family f, NSInteger current);

/// A family's members' names in its popup's order: English, marked for translation (T() shows them).
NSArray<NSString *> *names(Family f);
/// Opens a member of a family by its place in names(), as its popup does: kept as the one its menu item opens next.
void openMember(Family f, NSInteger member);

/// Import...: the Import family's member chosen last (LoTW the first time).
void cmdImport();
/// Export...: the Export family's member chosen last (Activation logs the first time).
void cmdExport();

}  // namespace families
