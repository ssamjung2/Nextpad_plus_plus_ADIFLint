// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The families of task windows: see Families.h. Its parts: each family's members, opening one in another's place, and the
// popup.
#import "Tools/Families.h"

#import "Tools/Imports.h"
#import "Tools/Labels.h"
#import "Foundation/L10n.h"
#import "Tools/LogTools.h"
#import "Foundation/PluginHost.h"
#import "UI/Controls.h"
#import "Tools/Uploads.h"
#import "Windowing/WindowFrames.h"

#include <string>

namespace families {
namespace {

struct Member {
    NSString *label;       // in the popup
    NSString *identifier;  // the window's: found by it, as its title is in the language it was made in
    void (*open)();        // shows the window
    bool remember = true;  // once chosen, the one its family's menu item opens next (not a window without the family popup)
};

const Member kImports[] = {
    {N(@"LoTW"), @"import.lotw.window", imports::cmdImportLotw},
    {N(@"QRZ.com Logbook"), @"import.qrz.window", imports::cmdImportQrzLogbook},
    {N(@"eQSL"), @"import.eqsl.window", imports::cmdImportEqsl},
    {@"eQSL.info", @"import.eqslinfo.window", imports::cmdImportEqslInfo},
    {@"DxQSO", @"import.dxqso.window", imports::cmdImportDxqso},
    {N(@"CSV file"), @"import.csv.window", logtools::cmdImportCsv},
    {N(@"WSJT-X log file"), @"compare.window", logtools::cmdImportWsjtxLog, false},
};
const Member kExports[] = {
    {N(@"Activation logs (POTA, WWFF, SOTA)"), @"export.activations.window", logtools::cmdExportPota},
    {N(@"CSV"), @"export.csv.window", logtools::cmdExportCsv},
    {N(@"Cabrillo"), @"export.cabrillo.window", logtools::cmdExportCabrillo},
    {N(@"QSL labels (PDF)"), @"export.labels.window", labels::cmdQslLabels},
};
const Member kUploads[] = {
    {N(@"QRZ.com Logbook"), @"upload.qrz.window", uploads::cmdUploadQrz},
    {N(@"LoTW (TQSL)"), @"upload.lotw.window", uploads::cmdUploadLotw},
    {N(@"Club Log"), @"upload.clublog.window", uploads::cmdUploadClubLog},
    {N(@"eQSL"), @"upload.eqsl.window", uploads::cmdUploadEqsl},
    {@"World Radio League", @"upload.wrl.window", uploads::cmdUploadWrl},
    {@"HRDLog.net", @"upload.hrdlog.window", uploads::cmdUploadHrdlog},
    {@"HamQTH", @"upload.hamqth.window", uploads::cmdUploadHamqth},
    {@"eQSL.info", @"upload.eqslinfo.window", uploads::cmdUploadEqslInfo},
    {@"ClubsOTA", @"upload.clubsota.window", uploads::cmdUploadClubsota},
    {@"Wavelog", @"upload.wavelog.window", uploads::cmdUploadWavelog},
    {@"DxQSO", @"upload.dxqso.window", uploads::cmdUploadDxqso},
    {@"QRZCQ", @"upload.qrzcq.window", uploads::cmdUploadQrzcq},
};

const Member *members(Family f, size_t *n) {
    switch (f) {
        case kImport: *n = std::size(kImports); return kImports;
        case kExport: *n = std::size(kExports); return kExports;
        case kUpload: *n = std::size(kUploads); return kUploads;
    }
    *n = 0;
    return nullptr;
}

const settings::Number &lastChosen(Family f) {
    return f == kImport ? settings::importLast : f == kExport ? settings::exportLast : settings::uploadLast;
}

NSWindow *windowIdentified(NSString *identifier) {
    for (NSWindow *w in NSApp.windows)
        if ([w.identifier isEqualToString:identifier]) return w;
    return nil;
}

// Opens member `index` (the first when out of range); with `from`, hides `from`, the member opening where it was left, or in
// `from`'s place (the same top left corner) when it never was.
void open(Family f, NSInteger index, NSWindow *from) {
    size_t n = 0;
    const Member *m = members(f, &n);
    if (index < 0 || (size_t)index >= n) index = 0;
    if (m[index].remember) lastChosen(f).set(index);
    m[index].open();
    NSWindow *to = windowIdentified(m[index].identifier);
    if (!from || !to || to == from) return;
    windowing::takePlace(to, from);
    [to makeKeyAndOrderFront:nil];
    [from orderOut:nil];
}

void openLast(Family f) {
    open(f, (NSInteger)lastChosen(f).get(), nil);
}

}  // namespace

NSPopUpButton *popup(Family f, NSInteger current) {
    size_t n = 0;
    const Member *m = members(f, &n);
    NSMutableArray *labels = [NSMutableArray array];
    for (size_t i = 0; i < n; ++i) [labels addObject:m[i].label];
    NSPopUpButton *p = ADIFPopup(labels);
    p.identifier = @"family.popup";
    [p selectItemAtIndex:current];
    __weak NSPopUpButton *weak = p;
    ADIFOnAction(p, ^{
        NSPopUpButton *me = weak;
        NSInteger chosen = me.indexOfSelectedItem;
        [me selectItemAtIndex:current];  // this window stays what it is
        if (chosen != current) open(f, chosen, me.window);
    });
    return p;
}

NSArray<NSString *> *names(Family f) {
    size_t n = 0;
    const Member *m = members(f, &n);
    NSMutableArray *out = [NSMutableArray array];
    for (size_t i = 0; i < n; ++i) [out addObject:m[i].label];
    return out;
}

void openMember(Family f, NSInteger member) { open(f, member, nil); }

void cmdImport() { openLast(kImport); }
void cmdExport() { openLast(kExport); }

}  // namespace families
