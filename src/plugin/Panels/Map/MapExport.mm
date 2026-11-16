// The map as a picture: Export PNG and Copy Map.
#import "Panels/Map/MapInternal.h"
#import "Foundation/L10n.h"
#import "Foundation/PluginHost.h"
#import "Foundation/Strings.h"
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>

using namespace adifhost;

namespace worldmap {

NSBitmapImageRep *mapImage();

void exportPng() {
    std::string base = documentName();
    if (size_t dot = base.rfind('.'); dot != std::string::npos) base.resize(dot);
    std::string path;
    if (const char *dir = getenv("ADIFLINT_TEST_SAVE_DIR")) {
        path = std::string(dir) + "/" + base + " map.png";
    } else {
        NSSavePanel *p = [NSSavePanel savePanel];
        p.nameFieldStringValue = ADIFString(base + " map.png");
        if (UTType *t = [UTType typeWithFilenameExtension:@"png"]) p.allowedContentTypes = @[ t ];
        if ([p runModal] != NSModalResponseOK || !p.URL) return;
        path = ADIFStd(p.URL.path);
    }
    NSData *png = [mapImage() representationUsingType:NSBitmapImageFileTypePNG properties:@{}];
    if (![png writeToFile:ADIFString(path) atomically:YES]) {
        setStatus("Could not save the map.");
        return;
    }
    setStatus("Saved " + ADIFStd(ADIFString(path).lastPathComponent) + ".");
}

// Copy Map: the picture Export PNG saves, on the clipboard (a test's own pasteboard in the tests).
void copyMap() {
    NSBitmapImageRep *rep = mapImage();
    NSData *png = [rep representationUsingType:NSBitmapImageFileTypePNG properties:@{}];
    const char *name = getenv("ADIFLINT_TEST_PASTEBOARD");
    NSPasteboard *pb = name ? [NSPasteboard pasteboardWithName:@(name)] : NSPasteboard.generalPasteboard;
    [pb clearContents];
    if (!png || ![pb setData:png forType:NSPasteboardTypePNG]) return setStatus(tr("Could not copy the map."));
    [pb setData:rep.TIFFRepresentation forType:NSPasteboardTypeTIFF];  // for the apps that read only TIFF
    setStatus(tr("Copied the map, as Export PNG would save it."));
}

// What the map shows now, legend included, at twice the screen's size.
NSBitmapImageRep *mapImage() {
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
    [mw.view drawRect:r];
    [NSGraphicsContext restoreGraphicsState];
    return rep;
}

}  // namespace worldmap
