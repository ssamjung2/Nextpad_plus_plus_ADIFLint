// SPDX-License-Identifier: GPL-3.0-or-later

// Pictures: a window or view saved as a PNG under ADIFLINT_SNAPSHOT_DIR, a view drawn into an sRGB bitmap so a check reads the
// colours drawn, unconverted, and the shapes of the marks that tell states apart.

#import "Harness.h"

// With ADIFLINT_SNAPSHOT_DIR set, save a window as a PNG (dark appearance, like
// the user's setup) so its layout can be looked at without the real editor.
void snapshot(NSWindow *w, const char *name) {
    if (!getenv("ADIFLINT_SNAPSHOT_DIR") || !w) return;
    w.appearance = [NSAppearance appearanceNamed:NSAppearanceNameDarkAqua];
    snapshotView(panelView(w), name);  // in the console its window has no content: the panel's view
}

// A view as a PNG, all of it (scrolled out of sight or not), in its window's appearance.
void snapshotView(NSView *v, const char *name) {
    const char *dir = getenv("ADIFLINT_SNAPSHOT_DIR");
    if (!dir || !v) return;
    [v layoutSubtreeIfNeeded];
    NSBitmapImageRep *rep = [v bitmapImageRepForCachingDisplayInRect:v.bounds];
    [v cacheDisplayInRect:v.bounds toBitmapImageRep:rep];
    // The window background is drawn by the window frame, not the content view:
    // compose the content over a dark-mode window colour so light text shows.
    NSBitmapImageRep *out = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL
                                                                    pixelsWide:rep.pixelsWide
                                                                    pixelsHigh:rep.pixelsHigh
                                                                 bitsPerSample:8
                                                               samplesPerPixel:4
                                                                      hasAlpha:YES
                                                                      isPlanar:NO
                                                                colorSpaceName:NSCalibratedRGBColorSpace
                                                                   bytesPerRow:0
                                                                  bitsPerPixel:0];
    out.size = rep.size;
    [NSGraphicsContext saveGraphicsState];
    [NSGraphicsContext setCurrentContext:[NSGraphicsContext graphicsContextWithBitmapImageRep:out]];
    [[NSColor colorWithCalibratedRed:0.17 green:0.17 blue:0.18 alpha:1] setFill];
    NSRectFill(NSMakeRect(0, 0, rep.size.width, rep.size.height));
    [rep drawInRect:NSMakeRect(0, 0, rep.size.width, rep.size.height)
           fromRect:NSZeroRect
          operation:NSCompositingOperationSourceOver
           fraction:1
     respectFlipped:NO
              hints:nil];
    [NSGraphicsContext restoreGraphicsState];
    NSData *png = [out representationUsingType:NSBitmapImageFileTypePNG properties:@{}];
    [png writeToFile:[NSString stringWithFormat:@"%s/%s.png", dir, name] atomically:YES];
}

NSBitmapImageRep *drawnImage(NSView *v, CGFloat scale) {
    NSInteger wide = v ? (NSInteger)std::lround(NSWidth(v.bounds) * scale) : 0, high = v ? (NSInteger)std::lround(NSHeight(v.bounds) * scale) : 0;
    if (wide <= 0 || high <= 0) return nil;
    NSBitmapImageRep *rep = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL
                                                                    pixelsWide:wide
                                                                    pixelsHigh:high
                                                                 bitsPerSample:8
                                                               samplesPerPixel:4
                                                                      hasAlpha:YES
                                                                      isPlanar:NO
                                                                colorSpaceName:NSDeviceRGBColorSpace
                                                                   bytesPerRow:0
                                                                  bitsPerPixel:0];
    rep = [rep bitmapImageRepByRetaggingWithColorSpace:NSColorSpace.sRGBColorSpace];
    rep.size = v.bounds.size;  // `scale` pixels a point
    [v displayRectIgnoringOpacity:v.bounds inContext:[NSGraphicsContext graphicsContextWithBitmapImageRep:rep]];
    return rep;
}

NSColor *drawnPixel(NSBitmapImageRep *rep, NSInteger x, NSInteger y) {
    if (!rep || x < 0 || y < 0 || x >= rep.pixelsWide || y >= rep.pixelsHigh) return nil;
    NSUInteger rgba[4] = {0, 0, 0, 0};
    [rep getPixel:rgba atX:x y:y];  // its bytes: colorAtX:y: of a bitmap tagged sRGB gives other values
    if (rgba[3] != 255) return nil;
    return [NSColor colorWithSRGBRed:rgba[0] / 255.0 green:rgba[1] / 255.0 blue:rgba[2] / 255.0 alpha:1];
}

NSColor *drawnColour(NSBitmapImageRep *rep, NSView *v, NSPoint at) {
    if (!rep || !v || NSIsEmptyRect(v.bounds)) return nil;
    double sx = rep.pixelsWide / NSWidth(v.bounds), sy = rep.pixelsHigh / NSHeight(v.bounds);
    double fromTop = v.isFlipped ? at.y - NSMinY(v.bounds) : NSMaxY(v.bounds) - at.y;  // the bitmap's rows run from the top
    return drawnPixel(rep, (NSInteger)std::floor((at.x - NSMinX(v.bounds)) * sx), (NSInteger)std::floor(fromTop * sy));
}

// A mark's shape: its alpha, fitted into a square of `side` pixels and centred, each pixel in or out.
static std::vector<bool> shapeOf(NSImage *mark, int side = 32) {
    std::vector<bool> in((size_t)(side * side), false);
    NSSize size = mark.size;
    if (!mark || size.width <= 0 || size.height <= 0) return in;
    NSBitmapImageRep *rep = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL
                                                                    pixelsWide:side
                                                                    pixelsHigh:side
                                                                 bitsPerSample:8
                                                               samplesPerPixel:4
                                                                      hasAlpha:YES
                                                                      isPlanar:NO
                                                                colorSpaceName:NSDeviceRGBColorSpace
                                                                   bytesPerRow:0
                                                                  bitsPerPixel:0];
    CGFloat fit = side / std::max(size.width, size.height);
    [NSGraphicsContext saveGraphicsState];
    [NSGraphicsContext setCurrentContext:[NSGraphicsContext graphicsContextWithBitmapImageRep:rep]];
    [mark drawInRect:NSMakeRect((side - size.width * fit) / 2, (side - size.height * fit) / 2, size.width * fit, size.height * fit)];
    [NSGraphicsContext restoreGraphicsState];
    for (int y = 0; y < side; ++y)
        for (int x = 0; x < side; ++x) {
            NSUInteger rgba[4] = {0, 0, 0, 0};
            [rep getPixel:rgba atX:x y:y];
            in[(size_t)(y * side + x)] = rgba[3] > 127;
        }
    return in;
}

static size_t shapesDiffer(const std::vector<bool> &a, const std::vector<bool> &b) {
    size_t differ = 0;
    for (size_t i = 0; i < a.size() && i < b.size(); ++i) differ += a[i] != b[i];
    return differ;
}

bool shapedAlike(NSImage *a, NSImage *b) { return shapesDiffer(shapeOf(a), shapeOf(b)) < 12; }

std::string voiceOverSays(NSView *v) {
    id value = v.accessibilityValue;
    NSString *label = v.accessibilityLabel ?: @"", *said = [value isKindOfClass:NSString.class] ? (NSString *)value : @"";
    return std::string(label.UTF8String) + (said.length ? std::string(label.length ? ", " : "") + said.UTF8String : "");
}

std::string statesUnlike(const std::vector<StateLook> &looks) {
    std::string off;
    std::vector<std::vector<bool>> shapes;
    for (const StateLook &l : looks) shapes.push_back(shapeOf(l.mark));
    for (size_t a = 0; a < looks.size(); ++a) {
        bool blank = std::none_of(shapes[a].begin(), shapes[a].end(), [](bool b) { return b; });
        if (blank) off += " " + looks[a].state + ": no mark;";
        for (size_t b = a + 1; b < looks.size(); ++b) {
            if (!blank && shapesDiffer(shapes[a], shapes[b]) < 12) off += " " + looks[a].state + " = " + looks[b].state + ";";
        }
        if (looks[a].words.empty() || looks[a].said.find(looks[a].words) == std::string::npos)
            off += " " + looks[a].state + ": says \"" + looks[a].said + "\";";
    }
    return off;
}
