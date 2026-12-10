// The map as a picture: Export PNG and Copy Map.
#import "Panels/Map/MapInternal.h"
#import "Foundation/Clipboard.h"
#import "Foundation/L10n.h"
#import "Foundation/PluginHost.h"
#import "Foundation/Strings.h"
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>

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

// Export PNG: the map as it is when chosen, saved where the save panel says. The panel a sheet on the window the Map is in: its own,
// or the Operating Console's when the Map is in a frame there (HIG Sheets: a sheet for a task in one window, which stays usable
// elsewhere); a panel of its own only when the Map is in no window that shows.
void exportPng() {
    std::string base = documentName();
    if (size_t dot = base.rfind('.'); dot != std::string::npos) base.resize(dot);
    NSBitmapImageRep *picture = mapImage();
    if (const char *dir = getenv("ADIFLINT_TEST_SAVE_DIR")) return savePng(picture, std::string(dir) + "/" + base + " map.png");
    NSSavePanel *p = [NSSavePanel savePanel];
    p.nameFieldStringValue = ADIFString(base + " map.png");
    if (UTType *t = [UTType typeWithFilenameExtension:@"png"]) p.allowedContentTypes = @[ t ];
    void (^chosen)(NSModalResponse) = ^(NSModalResponse r) {
        [p orderOut:nil];  // the panel gone before the file is written and the status line says so
        if (r == NSModalResponseOK && p.URL) savePng(picture, ADIFStd(p.URL.path));
    };
    NSWindow *in = mw.view.window;
    if (in.visible) [p beginSheetModalForWindow:in completionHandler:chosen];
    else chosen([p runModal]);
}

// Copy Map: the picture Export PNG saves, on the clipboard (a test's own pasteboard in the tests).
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
