// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The Map's terrain: Natural Earth's 1:50m shaded relief (public domain), as relief.jpg beside the plugin (tools/gen_relief.py
// made it): 8,192 x 4,096 8-bit grey in plate carrée, -180..180 and -90..90, 128 where the ground is flat. Drawn over the land just
// filled as shadows multiplied and light screened, so flat ground keeps the palette's colour in every palette. Its parts: the image
// and its smaller copies, the shades and cuts of them, the images kept for the screen, and the category's drawing and the tests'
// entries (MapView.h, the category Relief).
//
// Drawing:    with the base map (MapLayers.mm's drawBase: the ground's picture layer, or the map's), and the globe's turn's tiles.
// Memory:     the image and its copies, some 43 MB once read; 64 MB more kept for the screen while the terrain shows.
// Threading:  the main thread; Core Animation's queued drawing may hold a kept image past its owner, on its own thread.

#import "Panels/Map/MapView.h"
#import "Panels/Map/MapLayerTable.h"

#include <ImageIO/ImageIO.h>
#include <algorithm>
#include <array>
#include <atomic>
#include <cmath>
#include <dlfcn.h>
#include <string>
#include <sys/mman.h>
#include <vector>

#pragma mark - The image, its copies and their shades

namespace {

// The image, read once, and smaller copies of it (each half the last) for the globe zoomed out.
struct Relief {
    struct Level {
        std::vector<uint8_t> px;
        size_t w = 0, h = 0;
    };
    std::vector<Level> levels;  // [0] the full image
    // Over levels[0], as shadows and as light (shadeImages), and each a degree of latitude at a time, north first.
    CGImageRef shadow = nullptr, light = nullptr;
    std::vector<CGImageRef> shadowBands, lightBands;
    // Each level's, as shadows and as light ([0] the two above): what a cut is taken from.
    std::vector<CGImageRef> levelShadow, levelLight;
};

// A cut of a level's pixels (columns x0 to x1, rows y0 to y1 from the top) as shadows and light: parts of the level's own images
// (measured faster than images of their own over the same rows: 32 against 63 ms a step of a 4x pinch, with the benchmark's heavy
// layers), released by the caller.
struct Cut {
    CGImageRef shadow = nullptr, light = nullptr;
    CGRect onPlane = CGRectNull;  // where they go, Equirectangular (west, south, width, height in degrees)
    CGRect part = CGRectNull;     // the level's pixels they hold
};

// The grey read as shadows (0 black to 128 and over white) and as light (128 and under black, 255 white). The terrain is drawn twice
// through them (indexed colour spaces over the same pixels): the shadows multiplied, darkening the slopes away from the light; the lit
// slopes screened, lightening those facing it. Flat ground, white in the one and black in the other, keeps the palette's colour.
struct ShadeTables {
    unsigned char dark[256], lit[256];
};
const ShadeTables &shadeTables() {
    static const ShadeTables t = [] {
        ShadeTables s;
        for (int v = 0; v < 256; ++v) {
            s.dark[v] = (unsigned char)(v >= 128 ? 255 : std::lround(v * 255.0 / 128));
            s.lit[v] = (unsigned char)(v <= 128 ? 0 : std::lround((v - 128) * 255.0 / 127));
        }
        return s;
    }();
    return t;
}

// The grey through the tables as indexed colour spaces.
void shadeImages(CGDataProviderRef provider, size_t w, size_t h, CGImageRef *shadow, CGImageRef *light) {
    static CGColorSpaceRef shadows = nullptr, lights = nullptr;
    if (!shadows) {
        CGColorSpaceRef grey = CGColorSpaceCreateDeviceGray();
        shadows = CGColorSpaceCreateIndexed(grey, 255, shadeTables().dark);
        lights = CGColorSpaceCreateIndexed(grey, 255, shadeTables().lit);
        CGColorSpaceRelease(grey);
    }
    *shadow = CGImageCreate(w, h, 8, 8, w, shadows, (CGBitmapInfo)kCGImageAlphaNone, provider, nullptr, true, kCGRenderingIntentDefault);
    *light = CGImageCreate(w, h, 8, 8, w, lights, (CGBitmapInfo)kCGImageAlphaNone, provider, nullptr, true, kCGRenderingIntentDefault);
}

// The full image's kept bytes still mapped, wherever their last image is released (Core Animation's queued drawing may hold one
// past its owner, on its own thread): what reliefStoresForTests says.
std::atomic<size_t> gKeptMapped{0};
void unmapKept(void *, const void *data, size_t size) {
    munmap(const_cast<void *>(data), size);
    gKeptMapped -= size;
}

// The grey through the tables once, kept as grey images (device grey, as the indexed spaces' base), each with its own bytes: they
// live as long as the images, which Core Animation's queued drawing may hold past their owner. `mapped`, the full image's: its
// bytes mapped for it and given back to the system with the last image (malloc's would stay the process's, kept for its next block
// as large); the globe's samples, small, malloc's.
void keptImages(const uint8_t *grey, size_t w, size_t h, CGImageRef *shadow, CGImageRef *light, bool mapped = false) {
    static CGColorSpaceRef space = CGColorSpaceCreateDeviceGray();
    const ShadeTables &t = shadeTables();
    for (CGImageRef *out : {shadow, light}) {
        *out = nullptr;
        const unsigned char *table = out == shadow ? t.dark : t.lit;
        CGDataProviderRef provider = nullptr;
        if (mapped) {
            void *bytes = mmap(nullptr, w * h, PROT_READ | PROT_WRITE, MAP_ANON | MAP_PRIVATE, -1, 0);
            if (bytes == MAP_FAILED) continue;
            gKeptMapped += w * h;
            uint8_t *to = (uint8_t *)bytes;
            for (size_t i = 0; i < w * h; ++i) to[i] = table[grey[i]];
            provider = CGDataProviderCreateWithData(nullptr, bytes, w * h, unmapKept);  // unmapped when it goes (now, if not made)
        } else {
            CFMutableDataRef bytes = CFDataCreateMutable(nullptr, (CFIndex)(w * h));
            CFDataSetLength(bytes, (CFIndex)(w * h));
            uint8_t *to = CFDataGetMutableBytePtr(bytes);
            for (size_t i = 0; i < w * h; ++i) to[i] = table[grey[i]];
            provider = CGDataProviderCreateWithCFData(bytes);
            CFRelease(bytes);
        }
        if (!provider) continue;
        *out = CGImageCreate(w, h, 8, 8, w, space, (CGBitmapInfo)kCGImageAlphaNone, provider, nullptr, true, kCGRenderingIntentDefault);
        CGDataProviderRelease(provider);
    }
}

Cut cut(const Relief &r, size_t level, long x0, long y0, long x1, long y1) {
    Cut c;
    const Relief::Level &l = r.levels[level];
    x0 = std::clamp(x0, 0L, (long)l.w), x1 = std::clamp(x1, x0, (long)l.w), y0 = std::clamp(y0, 0L, (long)l.h), y1 = std::clamp(y1, y0, (long)l.h);
    if (x1 <= x0 || y1 <= y0 || level >= r.levelShadow.size() || !r.levelShadow[level] || !r.levelLight[level]) return c;
    CGRect part = CGRectMake(x0, y0, x1 - x0, y1 - y0);
    c.shadow = CGImageCreateWithImageInRect(r.levelShadow[level], part), c.light = CGImageCreateWithImageInRect(r.levelLight[level], part);
    c.part = part;
    c.onPlane = CGRectMake(-180 + x0 * 360.0 / l.w, 90 - y1 * 180.0 / l.h, (x1 - x0) * 360.0 / l.w, (y1 - y0) * 180.0 / l.h);
    return c;
}

// Shadows multiplied, then light screened, into `rect`.
void drawShade(CGContextRef ctx, CGRect rect, CGImageRef shadow, CGImageRef light, double strength) {
    if (!shadow || !light) return;
    CGContextSetBlendMode(ctx, kCGBlendModeMultiply);
    CGContextSetAlpha(ctx, strength);
    CGContextDrawImage(ctx, rect, shadow);
    CGContextSetBlendMode(ctx, kCGBlendModeScreen);
    CGContextSetAlpha(ctx, strength * 0.7);
    CGContextDrawImage(ctx, rect, light);
}

bool gReliefRead = false;  // relief() asked once (the image read, or found missing)

const Relief &relief() {
    static Relief r;
    static bool tried = false;
    if (tried) return r;
    tried = gReliefRead = true;
    Dl_info info{};
    if (!dladdr((const void *)&relief, &info) || !info.dli_fname) return r;
    std::string path = info.dli_fname;
    path = path.substr(0, path.find_last_of('/')) + "/relief.jpg";
    CFURLRef url = CFURLCreateFromFileSystemRepresentation(nullptr, (const UInt8 *)path.c_str(), (CFIndex)path.size(), false);
    CGImageSourceRef source = url ? CGImageSourceCreateWithURL(url, nullptr) : nullptr;
    CGImageRef decoded = source ? CGImageSourceCreateImageAtIndex(source, 0, nullptr) : nullptr;
    if (url) CFRelease(url);
    if (source) CFRelease(source);
    if (!decoded) return r;
    Relief::Level full;
    full.w = CGImageGetWidth(decoded), full.h = CGImageGetHeight(decoded);
    if (full.w < 360 || full.h < 180 || full.w != 2 * full.h) {
        CGImageRelease(decoded);
        return r;
    }
    full.px.assign(full.w * full.h, 128);
    CGColorSpaceRef grey = CGColorSpaceCreateDeviceGray();
    CGContextRef bitmap = CGBitmapContextCreate(full.px.data(), full.w, full.h, 8, full.w, grey, (CGBitmapInfo)kCGImageAlphaNone);
    if (bitmap) {
        CGContextDrawImage(bitmap, CGRectMake(0, 0, full.w, full.h), decoded);
        CGContextRelease(bitmap);
    }
    CGImageRelease(decoded);
    r.levels.push_back(std::move(full));
    while (r.levels.back().w > 1024) {  // each half the last, averaging 2 x 2
        const Relief::Level &big = r.levels.back();
        Relief::Level half;
        half.w = big.w / 2, half.h = big.h / 2;
        half.px.resize(half.w * half.h);
        for (size_t y = 0; y < half.h; ++y)
            for (size_t x = 0; x < half.w; ++x) {
                const uint8_t *a = &big.px[2 * y * big.w + 2 * x], *b = a + big.w;
                half.px[y * half.w + x] = (uint8_t)((a[0] + a[1] + b[0] + b[1] + 2) / 4);
            }
        r.levels.push_back(std::move(half));
    }
    CGColorSpaceRelease(grey);
    const Relief::Level &top = r.levels[0];
    // Static: the data outlives every image made over it.
    CGDataProviderRef provider = CGDataProviderCreateWithData(nullptr, top.px.data(), top.px.size(), nullptr);
    shadeImages(provider, top.w, top.h, &r.shadow, &r.light);
    CGDataProviderRelease(provider);
    if (r.shadow && r.light)
        for (int i = 0; i < 180; ++i) {
            size_t y0 = (size_t)std::lround(i * top.h / 180.0), y1 = (size_t)std::lround((i + 1) * top.h / 180.0);
            CGRect rows = CGRectMake(0, y0, top.w, y1 - y0);
            r.shadowBands.push_back(CGImageCreateWithImageInRect(r.shadow, rows));
            r.lightBands.push_back(CGImageCreateWithImageInRect(r.light, rows));
        }
    r.levelShadow.push_back(r.shadow), r.levelLight.push_back(r.light);
    for (size_t i = 1; i < r.levels.size(); ++i) {
        CGDataProviderRef p = CGDataProviderCreateWithData(nullptr, r.levels[i].px.data(), r.levels[i].px.size(), nullptr);
        CGImageRef sh = nullptr, li = nullptr;
        shadeImages(p, r.levels[i].w, r.levels[i].h, &sh, &li);
        CGDataProviderRelease(p);
        r.levelShadow.push_back(sh), r.levelLight.push_back(li);
    }
    return r;
}

// The grey at a point, between the four pixels round it.
double sample(const Relief::Level &l, double lon, double lat) {
    double fx = (lon + 180) / 360 * l.w - 0.5, fy = (90 - lat) / 180 * l.h - 0.5;
    double x0 = std::floor(fx), y0 = std::floor(fy), tx = fx - x0, ty = fy - y0;
    auto at = [&](double x, double y) {
        long xi = ((long)x % (long)l.w + (long)l.w) % (long)l.w;  // round the world east and west
        long yi = std::clamp((long)y, 0L, (long)l.h - 1);
        return (double)l.px[(size_t)yi * l.w + (size_t)xi];
    };
    return (at(x0, y0) * (1 - tx) + at(x0 + 1, y0) * tx) * (1 - ty) + (at(x0, y0 + 1) * (1 - tx) + at(x0 + 1, y0 + 1) * tx) * ty;
}

}  // namespace

#pragma mark - Kept for the screen

// The full image's shadows and light kept as grey images for the screen (the tables applied once; 64 MB, made the first time the
// screen shows the terrain), and each a degree of latitude at a time, north first (as relief()'s). On the screen Core Animation
// renders a layer's queued drawing and takes the two kinds otherwise: a grey image it puts on the GPU as it is, an indexed one it has
// CoreGraphics expand (and, shrunk, resample) on the CPU, some 150 to 300 ms at each new zoom. Enlarged, the two give the same pixels;
// shrunk (a flat map from 1x to about 3x), the GPU's filter and CoreGraphics' differ, up to some 30 levels in the slopes, whatever the
// grey images' colour space (measured on macOS 27). So the screen's drawing takes the kept images where they are enlarged and the
// indexed ones where they are shrunk, and shows the indexed images' picture at every zoom; drawn by CoreGraphics itself (through a
// parent, Export, the turn's tiles) the terrain is the indexed images'. Their bytes are mapped for them and given back to the system
// when the terrain is turned off and Core Animation's drawings let go of them (malloc keeps a freed block this large for its next use:
// measured, the 64 MB stay the process's while the terrain is off).
struct ReliefKept {
    CGImageRef shadow = nullptr, light = nullptr;
    std::vector<CGImageRef> shadowBands, lightBands;
    ~ReliefKept() {
        for (CGImageRef im : {shadow, light})
            if (im) CGImageRelease(im);
        for (auto *v : {&shadowBands, &lightBands})
            for (CGImageRef im : *v) CGImageRelease(im);
    }
};

namespace {

// The same cut of the kept images, released by the caller: none for a smaller copy's (the full image's alone are kept: a cut of a
// smaller copy is shrunk on the screen, so drawn from the indexed images there).
Cut keptCut(const ReliefKept *kept, size_t level, const Cut &c) {
    Cut k;
    if (!kept || level != 0 || !c.shadow) return k;
    k.shadow = CGImageCreateWithImageInRect(kept->shadow, c.part), k.light = CGImageCreateWithImageInRect(kept->light, c.part);
    k.onPlane = c.onPlane, k.part = c.part;
    return k;
}

}  // namespace

// The globe's terrain as last drawn, and the view it was drawn for; its shadows and light kept as grey images once drawn.
struct ReliefShown {
    std::vector<uint8_t> px;
    size_t w = 0, h = 0;
    CGRect rect = CGRectNull;  // on the plane
    std::array<double, 7> view{};
    CGImageRef shadow = nullptr, light = nullptr;
    void letGo() {
        for (CGImageRef im : {shadow, light})
            if (im) CGImageRelease(im);
        shadow = light = nullptr;
    }
    ~ReliefShown() { letGo(); }
};

#pragma mark - Drawing the terrain

@implementation ADIFMapView (Relief)

- (void)drawRelief:(CGContextRef)ctx land:(CGPathRef)land {
    MAP_INTERVAL("drawRelief");
    // No land to shade: a tile of the globe's turn's pictures with none (turnBasePath's cut leaves its path empty). Quartz clips
    // nothing to an empty path, so the terrain would cover the tile's clear ocean, its Multiply over the clear pixels laying the
    // shadow image's white (the flat sea) on it: grey blocks over the ocean while the globe turns.
    if (_look.terrain <= 0 || !land || CGPathIsEmpty(land)) return;
    // Zoomed in past the relief's own detail (some 23 pixels a degree), it fades out.
    double fade = std::clamp((48 - _zoom) / (48 - 16), 0.0, 1.0);
    if (fade <= 0) return;
    const Relief &r = relief();
    if (!r.shadow || !r.light) return;
    // The kept images for the screen alone, where Core Animation enlarges a part (it shrinks a kept image on the GPU, otherwise than an
    // indexed one); everywhere else the indexed images: through a parent (a picture, Export) and the turn's tiles, drawn by
    // CoreGraphics itself (drawn from the kept images, the Map's picture through a parent at a pinch's end differs by a level or two
    // in a row, measured, though CoreGraphics alone draws the two to the same bytes).
    const ReliefKept *kept = _drawingForScreen ? [self keptRelief] : nullptr;
    bool usedKept = false, usedIndexed = false;
    auto shade = [&](CGRect rect, CGImageRef keptShadow, CGImageRef keptLight, CGImageRef shadow, CGImageRef light, double strength) {
        bool fromKept = keptShadow && keptLight && _drawingForScreen;
        if (fromKept) {
            CGAffineTransform m = CGContextGetCTM(ctx);
            double wide = std::hypot(m.a, m.b) * rect.size.width, high = std::hypot(m.c, m.d) * rect.size.height;  // device pixels
            fromKept = wide >= CGImageGetWidth(shadow) && high >= CGImageGetHeight(shadow);
        }
        (fromKept ? usedKept : usedIndexed) = true;
        drawShade(ctx, rect, fromKept ? keptShadow : shadow, fromKept ? keptLight : light, strength);
    };
    NSRect b = self.bounds;
    double ppu = [self ppu];
    CGRect view = CGRectMake(_cx - b.size.width / 2 / ppu, _cy - b.size.height / 2 / ppu, b.size.width / ppu, b.size.height / ppu);
    if (_inFrame && !NSEqualRects(_frameArea, b)) {  // the ground's area (MapPicture.mm): the plane it covers, in its own frame
        double x0, y0, x1, y1;
        _frameTransform.toPlane(NSMakePoint(NSMinX(_frameArea), NSMinY(_frameArea)), &x0, &y0);
        _frameTransform.toPlane(NSMakePoint(NSMaxX(_frameArea), NSMaxY(_frameArea)), &x1, &y1);
        view = CGRectMake(x0, y0, x1 - x0, y1 - y0);
    }
    CGContextSaveGState(ctx);
    CGContextAddPath(ctx, land);
    CGContextEOClip(ctx);
    double strength = (_look.terrain >= 2 ? 0.9 : 0.5) * fade;
    CGContextSetInterpolationQuality(ctx, kCGInterpolationHigh);
    // A gesture's frame on a flat map, a tile of the turn's picture: a cut of the copy whose pixels a device pixel at most apart (by
    // the context's own scale: a device pixel a plane unit), of the part it shows, never magnified past what the image itself gives.
    // Drawing the whole image costs its conversion, some 180 ms (measured), whatever part of it shows.
    bool cutting = (self.gesturing && !_drawingOne) || _drawingTurn;
    if (cutting && !_drawingTurn && _pr.kind() != adif::Projection::Globe) _gesture.cut = true;  // its end draws the whole image again
    size_t cutLevel = 0;
    if (cutting) {
        CGAffineTransform m = CGContextGetCTM(ctx);
        double perUnit = std::hypot(m.a, m.b);  // device pixels a plane unit (a degree of longitude on the flat maps)
        while (cutLevel + 1 < r.levels.size() && r.levels[cutLevel + 1].w / 360.0 >= perUnit) ++cutLevel;
    }
    const Relief::Level &cutFrom = r.levels[cutLevel];
    auto columns = [&](double west, double east, long *x0, long *x1) {
        *x0 = (long)std::floor((std::max(west, -180.0) + 180) / 360 * cutFrom.w) - 2,
            *x1 = (long)std::ceil((std::min(east, 180.0) + 180) / 360 * cutFrom.w) + 2;
    };
    // The flat maps draw the image itself (in bands of latitude for Mercator and Equal Earth, whose rows aren't evenly spaced); the
    // globe samples it for each few points of the view, again only when the view moves.
    switch (_pr.kind()) {
        case adif::Projection::Equirectangular:
            if (cutting) {
                long x0, x1;
                columns(CGRectGetMinX(view), CGRectGetMaxX(view), &x0, &x1);
                long y0 = (long)std::floor((90 - std::min(CGRectGetMaxY(view), 90.0)) / 180 * cutFrom.h) - 2;
                long y1 = (long)std::ceil((90 - std::max(CGRectGetMinY(view), -90.0)) / 180 * cutFrom.h) + 2;
                Cut c = cut(r, cutLevel, x0, y0, x1, y1), k = keptCut(kept, cutLevel, c);
                shade(c.onPlane, k.shadow, k.light, c.shadow, c.light, strength);
                CGImageRelease(c.shadow), CGImageRelease(c.light), CGImageRelease(k.shadow), CGImageRelease(k.light);
                break;
            }
            shade(CGRectMake(-180, -90, 360, 180), kept ? kept->shadow : nullptr, kept ? kept->light : nullptr, r.shadow, r.light, strength);
            break;
        case adif::Projection::Mercator:
        case adif::Projection::EqualEarth:
            for (size_t i = 0; i < r.shadowBands.size(); ++i) {  // each degree of latitude as wide as the map is half-way down it
                double north = 90.0 - i, south = north - 1, x, top, bottom, edge, y;
                if (_pr.kind() == adif::Projection::Mercator && north > 85.1) continue;  // past its limit, where it stops
                _pr.forward(0, north, &x, &top);
                _pr.forward(0, south, &x, &bottom);
                _pr.forward(180, north - 0.5, &edge, &y);
                CGRect band = CGRectMake(-edge, bottom, 2 * edge, top - bottom);
                if (band.size.height <= 1e-9 || !CGRectIntersectsRect(band, view)) continue;
                if (cutting) {  // the band's rows of the level, its columns in view (a longitude is x / edge * 180 along it)
                    long x0, x1;
                    columns(CGRectGetMinX(view) / edge * 180, CGRectGetMaxX(view) / edge * 180, &x0, &x1);
                    long y0 = (long)std::lround(i * cutFrom.h / 180.0), y1 = (long)std::lround((i + 1) * cutFrom.h / 180.0);
                    Cut c = cut(r, cutLevel, x0, y0, x1, y1), k = keptCut(kept, cutLevel, c);
                    if (!c.shadow) continue;
                    CGRect part = CGRectMake(c.onPlane.origin.x / 180 * edge, bottom, c.onPlane.size.width / 180 * edge, top - bottom);
                    shade(part, k.shadow, k.light, c.shadow, c.light, strength);
                    CGImageRelease(c.shadow), CGImageRelease(c.light), CGImageRelease(k.shadow), CGImageRelease(k.light);
                    continue;
                }
                shade(band, kept ? kept->shadowBands[i] : nullptr, kept ? kept->lightBands[i] : nullptr, r.shadowBands[i], r.lightBands[i], strength);
            }
            break;
        case adif::Projection::Globe: {
            CGRect rect = CGRectIntersection(view, CGRectMake(-180 / M_PI, -180 / M_PI, 360 / M_PI, 360 / M_PI));  // the disc's box
            if (CGRectIsEmpty(rect)) break;
            std::array<double, 7> key{_pr.centerLat(), _pr.centerLon(), rect.origin.x, rect.origin.y, rect.size.width, rect.size.height, ppu};
            if (!_reliefShown) _reliefShown = std::make_shared<ReliefShown>();
            ReliefShown &shown = *_reliefShown;
            if (shown.view != key || shown.px.empty()) {
                // A sample every point or so, fewer in a big window; from the copy whose pixels are
                // about as far apart as the samples, so the zoomed-out globe isn't grainy.
                double pixels = rect.size.width * ppu * rect.size.height * ppu;
                if (_drawingTurn) {  // a tile of the turn's region (MapTurn.mm): sampled as the view itself is, however large the tile
                    CGRect seen = CGRectIntersection(CGRectMake(_cx - b.size.width / 2 / ppu, _cy - b.size.height / 2 / ppu, b.size.width / ppu,
                                                                b.size.height / ppu),
                                                     CGRectMake(-180 / M_PI, -180 / M_PI, 360 / M_PI, 360 / M_PI));
                    pixels = seen.size.width * ppu * seen.size.height * ppu;
                }
                double step = std::max(1.0, std::sqrt(pixels / 600000));
                shown.w = (size_t)std::max(1.0, std::ceil(rect.size.width * ppu / step));
                shown.h = (size_t)std::max(1.0, std::ceil(rect.size.height * ppu / step));
                double perDegree = ppu / step;  // samples a degree, at the centre
                size_t level = 0;
                while (level + 1 < r.levels.size() && r.levels[level + 1].w / 360.0 >= perDegree) ++level;
                const Relief::Level &l = r.levels[level];
                shown.px.assign(shown.w * shown.h, 128);
                for (size_t yy = 0; yy < shown.h; ++yy)
                    for (size_t xx = 0; xx < shown.w; ++xx) {
                        double px = rect.origin.x + (xx + 0.5) * rect.size.width / shown.w;
                        double py = CGRectGetMaxY(rect) - (yy + 0.5) * rect.size.height / shown.h;  // row 0 at the top
                        double lon, lat;
                        if (_pr.inverse(px, py, &lon, &lat)) shown.px[yy * shown.w + xx] = (uint8_t)std::lround(sample(l, lon, lat));
                    }
                shown.rect = rect, shown.view = key;
                shown.letGo();
            }
            if (kept && !shown.shadow) keptImages(shown.px.data(), shown.w, shown.h, &shown.shadow, &shown.light);
            CFDataRef bytes = CFDataCreate(nullptr, shown.px.data(), (CFIndex)shown.px.size());  // its own copy, however long the images live
            CGDataProviderRef provider = CGDataProviderCreateWithCFData(bytes);
            CFRelease(bytes);
            CGImageRef shadow = nullptr, light = nullptr;
            shadeImages(provider, shown.w, shown.h, &shadow, &light);
            shade(shown.rect, kept ? shown.shadow : nullptr, kept ? shown.light : nullptr, shadow, light, strength);
            CGImageRelease(shadow);
            CGImageRelease(light);
            CGDataProviderRelease(provider);
            break;
        }
    }
    CGContextRestoreGState(ctx);
    if (usedKept) ++_reliefDrawn[0];
    if (usedIndexed) ++_reliefDrawn[1];
}

#pragma mark - The kept images, made and let go

// The full image's shadows and light kept as grey images, made the first time the screen draws the terrain after it was off; nil
// when the image is missing (and for the harness's reference, setReliefIndexedForTests:).
- (const ReliefKept *)keptRelief {
    if (_reliefIndexedForTests) return nullptr;
    if (_reliefKept) return _reliefKept.get();
    const Relief &r = relief();
    if (r.levels.empty()) return nullptr;
    auto k = std::make_shared<ReliefKept>();
    const Relief::Level &top = r.levels[0];
    keptImages(top.px.data(), top.w, top.h, &k->shadow, &k->light, true);
    if (!k->shadow || !k->light) return nullptr;  // (k's going releases whichever was made)
    for (int i = 0; i < 180; ++i) {  // as relief()'s bands
        size_t y0 = (size_t)std::lround(i * top.h / 180.0), y1 = (size_t)std::lround((i + 1) * top.h / 180.0);
        CGRect rows = CGRectMake(0, y0, top.w, y1 - y0);
        k->shadowBands.push_back(CGImageCreateWithImageInRect(k->shadow, rows));
        k->lightBands.push_back(CGImageCreateWithImageInRect(k->light, rows));
    }
    _reliefKept = k;
    ++_reliefMade;
    return k.get();
}

- (void)letGoOfRelief {
    if (_reliefShown) _reliefShown->letGo();
    if (!_reliefKept) return;
    _reliefKept.reset();
    ++_reliefFreed;
}

#pragma mark - For the harness and the benchmark

- (NSString *)reliefStoresForTests {
    if (!gReliefRead) return @"relief.grey 0.0, relief.kept 0.0";  // not read until the terrain is first drawn
    size_t grey = 0;
    for (const Relief::Level &l : relief().levels) grey += l.px.size();
    return [NSString stringWithFormat:@"relief.grey %.1f, relief.kept %.1f", grey / 1048576.0, gKeptMapped.load() / 1048576.0];
}

- (NSString *)reliefDrawsForTests {
    return [NSString stringWithFormat:@"drawn kept %zu, indexed %zu; kept made %zu, let go %zu, held %s", _reliefDrawn[0], _reliefDrawn[1],
                                      _reliefMade, _reliefFreed, _reliefKept ? "yes" : "no"];
}

- (void)setReliefIndexedForTests:(BOOL)indexed {
    _reliefIndexedForTests = indexed;
    if (_reliefShown) _reliefShown->letGo();
    _groundMarked = YES;
    [self markLayers:mapview::layerBit(mapview::PictureLayer::Ground) | mapview::layerBit(mapview::PictureLayer::Map)];  // the terrain's
}

@end
