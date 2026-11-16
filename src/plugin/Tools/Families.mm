#import "Tools/Families.h"

#import "Tools/Imports.h"
#import "Tools/Labels.h"
#import "Foundation/L10n.h"
#import "Tools/LogTools.h"
#import "Foundation/PluginHost.h"
#import "UI/Controls.h"
#import "Tools/Uploads.h"

#include <string>

namespace families {
namespace {

struct Member {
    NSString *label;    // in the popup
    NSString *title;    // the window's title
    void (*open)();     // shows the window
    bool remember = true;  // Import... opens it next time (not a window without the family popup)
};

const Member kImports[] = {
    {N(@"LoTW"), N(@"Import from LoTW"), imports::cmdImportLotw},
    {N(@"QRZ.com Logbook"), N(@"Import from QRZ.com Logbook"), imports::cmdImportQrzLogbook},
    {N(@"eQSL"), N(@"Import from eQSL"), imports::cmdImportEqsl},
    {@"eQSL.info", @"Import from eQSL.info", imports::cmdImportEqslInfo},
    {@"DxQSO", @"Import from DxQSO", imports::cmdImportDxqso},
    {N(@"CSV file"), N(@"Import CSV"), logtools::cmdImportCsv},
    {N(@"WSJT-X log file"), N(@"Compare and Merge Logs"), logtools::cmdImportWsjtxLog, false},
};
const Member kExports[] = {
    {N(@"Activation logs (POTA, WWFF, SOTA)"), N(@"Export Activation Logs"), logtools::cmdExportPota},
    {N(@"CSV"), N(@"Export CSV"), logtools::cmdExportCsv},
    {N(@"Cabrillo"), N(@"Export Cabrillo"), logtools::cmdExportCabrillo},
    {N(@"QSL labels (PDF)"), N(@"Print QSL Labels"), labels::cmdQslLabels},
};
const Member kUploads[] = {
    {N(@"QRZ.com Logbook"), N(@"Upload to QRZ.com Logbook"), uploads::cmdUploadQrz},
    {N(@"LoTW (TQSL)"), N(@"Upload to LoTW (TQSL)"), uploads::cmdUploadLotw},
    {N(@"Club Log"), N(@"Upload to Club Log"), uploads::cmdUploadClubLog},
    {N(@"eQSL"), N(@"Upload to eQSL"), uploads::cmdUploadEqsl},
    {@"World Radio League", @"Upload to World Radio League", uploads::cmdUploadWrl},
    {@"HRDLog.net", @"Upload to HRDLog.net", uploads::cmdUploadHrdlog},
    {@"HamQTH", @"Upload to HamQTH", uploads::cmdUploadHamqth},
    {@"eQSL.info", @"Upload to eQSL.info", uploads::cmdUploadEqslInfo},
    {@"ClubsOTA", @"Upload to ClubsOTA", uploads::cmdUploadClubsota},
    {@"Wavelog", @"Upload to Wavelog", uploads::cmdUploadWavelog},
    {@"DxQSO", @"Upload to DxQSO", uploads::cmdUploadDxqso},
    {@"QRZCQ", @"Upload to QRZCQ", uploads::cmdUploadQrzcq},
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

const char *settingKey(Family f) { return f == kImport ? "importLast" : f == kExport ? "exportLast" : "uploadLast"; }

NSWindow *windowTitled(NSString *title) {
    for (NSWindow *w in NSApp.windows)
        if ([w.title isEqualToString:title]) return w;
    return nil;
}

// Open member `index`; with `from`, in its place (same top-left corner), hiding it.
void open(Family f, NSInteger index, NSWindow *from) {
    size_t n = 0;
    const Member *m = members(f, &n);
    if (index < 0 || (size_t)index >= n) index = 0;
    if (m[index].remember) adifhost::setSetting(settingKey(f), std::to_string(index));
    m[index].open();
    NSWindow *to = windowTitled(T(m[index].title));  // as the window shows it
    if (!from || !to || to == from) return;
    NSRect r = to.frame;
    r.origin.x = NSMinX(from.frame);
    r.origin.y = NSMaxY(from.frame) - r.size.height;
    [to setFrame:r display:YES];
    [to makeKeyAndOrderFront:nil];
    [from orderOut:nil];
}

void openLast(Family f) {
    std::string s = adifhost::setting(settingKey(f));
    open(f, s.empty() ? 0 : (NSInteger)std::atoi(s.c_str()), nil);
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

void cmdImport() { openLast(kImport); }
void cmdExport() { openLast(kExport); }

}  // namespace families
