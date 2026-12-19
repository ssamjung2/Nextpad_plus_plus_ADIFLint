// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The map as a picture: Export PNG and Copy Map. Its parts: exportPng, copyMap (interface in MapInternal.h); the picture and its
// saving, file-private.

#import "Panels/Map/MapInternal.h"
#import "Foundation/Clipboard.h"
#import "Foundation/L10n.h"
#import "Foundation/PluginHost.h"
#import "Foundation/Strings.h"
#import "UI/Presenting.h"

using namespace adifhost;

namespace map {

static NSBitmapImageRep *mapImage();

// The picture saved at `path`, the outcome in the status line.
static void savePng(NSBitmapImageRep *picture, const std::string &path) {
    NSData *png = [picture representationUsingType:NSBitmapImageFileTypePNG properties:@{}];
    if (![png writeToFile:ADIFString(path) atomically:YES]) {
        setStatus("Could not save the map.");
        return;
    }
    setStatus("Saved " + ADIFStd(ADIFString(path).lastPathComponent) + ".");
}

// The save panel a sheet on the window the Map is in: its own, or the Operating Console's when the Map is in a frame there
// (ui::chooseSave, as every plugin window's: HIG Sheets, a sheet for a task in one window, which stays usable elsewhere); app-modal
// only when the Map is in no window that shows. The harness's ADIFLINT_TEST_SAVE_DIR answers at once.
void exportPng() {
    std::string base = documentName();
    if (size_t dot = base.rfind('.'); dot != std::string::npos) base.resize(dot);
    NSBitmapImageRep *picture = mapImage();
    ui::chooseSave(mw.view.window, ADIFString(base + " map.png"), @[ @"png" ], ^(const std::string &path) {
        if (!path.empty()) savePng(picture, path);
    });
}

// On clipboard::pasteboard(): the general pasteboard, or a test's own in the tests.
void copyMap() {
    NSBitmapImageRep *rep = mapImage();
    NSData *png = [rep representationUsingType:NSBitmapImageFileTypePNG properties:@{}];
    NSPasteboard *pb = clipboard::pasteboard();
    [pb clearContents];
    if (!png || ![pb setData:png forType:NSPasteboardTypePNG]) return setStatus(tr("Could not copy the map."));
    [pb setData:rep.TIFFRepresentation forType:NSPasteboardTypeTIFF];  // for the apps that read only TIFF
    setStatus(tr("Copied the map, as Export PNG would save it."));
}

// What the map shows now, legend included, at twice the screen's size.
static NSBitmapImageRep *mapImage() {
    NSRect r = mw.view.bounds;
    NSBitmapImageRep *rep = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:nullptr
                                                                    pixelsWide:(NSInteger)(r.size.width * 2)
                                                                    pixelsHigh:(NSInteger)(r.size.height * 2)
                                                                 bitsPerSample:8
                                                               samplesPerPixel:4
                                                                      hasAlpha:YES
                                                                      isPlanar:NO
                                                                colorSpaceName:NSDeviceRGBColorSpace
                                                                   bytesPerRow:0
                                                                  bitsPerPixel:0];
    rep.size = r.size;
    [NSGraphicsContext saveGraphicsState];
    NSGraphicsContext.currentContext = [NSGraphicsContext graphicsContextWithBitmapImageRep:rep];
    [mw.view drawPicture:r];
    [NSGraphicsContext restoreGraphicsState];
    return rep;
}

}  // namespace map
