// SPDX-License-Identifier: GPL-3.0-or-later

// The globe turned on the GPU during a gesture. Two pictures of the map's features (the map and sky layers' parts, MapLayerTable.h's
// kTurnedLayers), each a Metal texture in the window's colour space, are wrapped onto the disc at each step by a fragment shader: the
// place under each pixel by the inverse of the globe's orthographic projection (adif_projection.cpp's Projector::inverse, Snyder 1987
// eqs. 20-14 and 20-15), under the background, the air and the light drawBase gives the globe. A step costs the GPU a fraction of a
// millisecond whatever the log.
//   - The region's: the view and a margin round it, drawn by the view's own parts in its own projection (the globe turned as the view
//     is) at kRegionDensity times its pixels: a turn shows the rest frame's drawing rotated and resampled. Made first, at every zoom.
//   - The world's: the whole world in the Equirectangular projection, for the disc's rim and the far side a turn brings round, as
//     wide as the disc's middle needs at a quarter more than the zoom it is drawn for, from kWorldLeast to kWorldMost texels; made only
//     while the view shows the rim.
// Sharpness (the owner's minimum, 2026-11-25): no pixel of the disc's middle shows a picture magnified past one texel to a device
// pixel, and those are the region's; none of its rim past 1.1 (kInner, kLeastTexels, kRimTexels below). The shader reads, at each pixel,
// the region's picture where it is there and not magnified, else the world's (Catmull-Rom over the level the footprint needs, the GPU's
// anisotropic reads where the footprint is drawn out); each step's coverage (turnCovers) checks the same at points over the view, and
// where the pictures don't hold it the gesture draws the surface's layers again instead (MapGesture.mm).
// Making: each picture is drawn in tiles, a few at a time in the run loop's default mode while the Map is still (makeTurnSlice: at most
// kSliceBudget a turn of the run loop, a tile at least), never during a gesture; a gesture that begins before they are ready draws the
// layers at each step.
//
// Hosting:   a layer-hosting view in the picture's frame, over the marks' mover (MapGesture.mm), its Metal layer shown only while a
//            gesture turns the globe.
// Threading: the main thread; the GPU draws a step's frame from the textures and the numbers handed to it with the command buffer,
//            nothing of the Map's read off the main thread. The command buffer's completion handler (Metal's own thread) writes only
//            the step's GPU time, an atomic the tests' hook reads.
// Memory:    the world's picture at most kWorldMost x kWorldMost / 2 texels and the region's (the view and its margin at kRegionDensity
//            times its pixels), each with its mipmaps (a third more), BGRA 8 bits; while one is drawn again, the old one too until the
//            new one is done; both let go when the globe isn't shown.
// See:       Panels/Map/MapLayerTable.h; Panels/Map/MapGesture.mm; docs/WINDOWING_ARCHITECTURE.md, G5.

#import "Panels/Map/MapView.h"
#import "Panels/Map/MapCaches.h"
#import "Panels/Map/MapLayerTable.h"
#import "Foundation/MainThread.h"

#import <Metal/Metal.h>
#import <QuartzCore/QuartzCore.h>
#include <simd/simd.h>

#include <algorithm>
#include <atomic>
#include <cmath>
#include <numeric>
#include <string>

using namespace mapview;

namespace {

// The world's picture: wide enough for kWorldHeadroom times the disc's middle's pixels round the world at the zoom it is drawn for,
// in steps of 512, from kWorldLeast to kWorldMost (10,240: 267 MiB with its mipmaps; enough for the rim at kRimTexels until the view
// shows no rim, some 1.9x in a 900-point view; Metal allows 16,384 on this GPU family, 688 MiB).
constexpr int kWorldLeast = 2048, kWorldMost = 10240;
constexpr double kWorldHeadroom = 1.25;
// The region's: the view and this margin each way (points; the ground's), at this many times the view's pixels (a pinch in by half
// again, and the turn's foreshortening, before it is magnified).
constexpr double kRegionMargin = 256, kRegionDensity = 1.5;
// Drawn in tiles this many texels square, as many as fit in this long a turn of the run loop (one tile at least).
constexpr int kTile = 512;
constexpr double kSliceBudget = 0.006;
// The sharpness kept: texels a device pixel at least inside this share of the disc's radius (60 degrees from its middle, foreshortened
// less than twice; a hundredth under one for rounding), and only from the region's picture, drawn in the view's own projection (the
// world's, Equirectangular, draws a border along a parallel as a curve where the globe draws a chord, and thins the strokes that run
// north and south: measured, report h8m2c section 3b); on the rim outside it, from either picture, magnified 1.1 times at most along
// the rim (across it the rim is foreshortened twice and more).
constexpr double kLeastTexels = 0.99, kInner = 0.866, kRimTexels = 0.9;

// The shader: a triangle over the drawable, each pixel the globe as drawBase draws it: the background and the air round the disc,
// the ocean lit from the upper left, the denser of the two pictures at the place there, the edge turning away into shadow; by Night
// recoloured as the Night palette's reds (mapview::nightPixel's formula).
const char *kShader = R"(
#include <metal_stdlib>
using namespace metal;
struct Out { float4 pos [[position]]; };
vertex Out turnVertex(uint vid [[vertex_id]]) {
    float2 p = float2((vid << 1) & 2, vid & 2);
    Out o;
    o.pos = float4(p * 2.0 - 1.0, 0, 1);
    return o;
}
struct Turn {
    float4 background, oceanLit, ocean, oceanShade, air;
    float2 centre;
    float radius, sinLat, cosLat, lon0, edge, night;
    float rSinLat, rCosLat, rLon0;
    float2 rScale, rOffset;
    int hasRegion;
};
// Catmull-Rom over 4 x 4 texels of one level, by 9 bilinear reads (each pair of middle weights merged into one read); premultiplied,
// its overshoot kept inside its alpha.
float4 catmullRom(texture2d<float> t, sampler s, float2 uv, float lod) {
    float2 size = float2(t.get_width(uint(lod)), t.get_height(uint(lod)));
    float2 p = uv * size, p1 = floor(p - 0.5) + 0.5, f = p - p1;
    float2 w0 = f * (-0.5 + f * (1.0 - 0.5 * f)), w1 = 1.0 + f * f * (-2.5 + 1.5 * f);
    float2 w2 = f * (0.5 + f * (2.0 - 1.5 * f)), w3 = f * f * (-0.5 + 0.5 * f);
    float2 w12 = w1 + w2, p12 = (p1 + w2 / w12) / size, p0 = (p1 - 1.0) / size, p3 = (p1 + 2.0) / size;
    float4 c = float4(0);
    c += t.sample(s, float2(p0.x, p0.y), level(lod)) * w0.x * w0.y;
    c += t.sample(s, float2(p12.x, p0.y), level(lod)) * w12.x * w0.y;
    c += t.sample(s, float2(p3.x, p0.y), level(lod)) * w3.x * w0.y;
    c += t.sample(s, float2(p0.x, p12.y), level(lod)) * w0.x * w12.y;
    c += t.sample(s, float2(p12.x, p12.y), level(lod)) * w12.x * w12.y;
    c += t.sample(s, float2(p3.x, p12.y), level(lod)) * w3.x * w12.y;
    c += t.sample(s, float2(p0.x, p3.y), level(lod)) * w0.x * w3.y;
    c += t.sample(s, float2(p12.x, p3.y), level(lod)) * w12.x * w3.y;
    c += t.sample(s, float2(p3.x, p3.y), level(lod)) * w3.x * w3.y;
    c = clamp(c, 0.0, 1.0);
    return float4(min(c.rgb, c.a), c.a);
}
// A picture at `uv`, the pixel's footprint `gx`, `gy` (uv a pixel across and down): Catmull-Rom at the level the footprint needs where
// it is about round (a tenth more of the sharp frame's edges kept than the GPU's trilinear reads: measured, report h8m2c section 3b);
// the GPU's trilinear, anisotropic reads where it is drawn out (toward the rim).
float4 pictureAt(texture2d<float> t, float2 uv, float2 gx, float2 gy, sampler hw, sampler one) {
    float2 size = float2(t.get_width(), t.get_height());
    float a = length(gx * size), b = length(gy * size), most = max(a, b), least = max(min(a, b), 1e-6);
    if (most / least > 2.0) return t.sample(hw, uv, gradient2d(gx, gy));
    float lod = clamp(floor(log2(max(most, 1.0))), 0.0, float(t.get_num_mip_levels() - 1));
    return catmullRom(t, one, uv, lod);
}
fragment float4 turnFragment(Out in [[stage_in]], constant Turn &u [[buffer(0)]], texture2d<float> world [[texture(0)]],
                             texture2d<float> region [[texture(1)]], sampler worldHw [[sampler(0)]], sampler worldOne [[sampler(1)]],
                             sampler regionHw [[sampler(2)]], sampler regionOne [[sampler(3)]]) {
    float2 d = (in.pos.xy - u.centre) / u.radius;
    float X = d.x, Y = -d.y, rho = length(d);
    // The place under the pixel (Snyder 20-14 and 20-15, with sin c = rho on the near side).
    float cc = sqrt(max(0.0, 1.0 - rho * rho));
    float sinLat = clamp(cc * u.sinLat + Y * u.cosLat, -1.0, 1.0), lat = asin(sinLat), cosLat = cos(lat);
    float lon = u.lon0 + atan2(X, u.cosLat * cc - Y * u.sinLat);
    // The world's picture there; its derivatives by whichever of u and u half way round is continuous (no seam at the 180th meridian).
    float2 uv = float2(fract(lon / (2.0 * M_PI_F) + 0.5), 0.5 - lat / M_PI_F);
    float2 uvShifted = float2(fract(uv.x + 0.5), uv.y);
    float2 dx1 = dfdx(uv), dy1 = dfdy(uv), dx2 = dfdx(uvShifted), dy2 = dfdy(uvShifted);
    float2 gx = abs(dx1.x) <= abs(dx2.x) ? dx1 : dx2, gy = abs(dy1.x) <= abs(dy2.x) ? dy1 : dy2;
    float2 wsize = float2(world.get_width(), world.get_height());
    float worldTexels = min(length(gx * wsize), length(gy * wsize));
    // The region's: the place in the globe's projection turned to the region's centre (Snyder 20-3 and 20-4), on its near side.
    float dl = lon - u.rLon0, cosC = u.rSinLat * sinLat + u.rCosLat * cosLat * cos(dl);
    float2 rt = u.rOffset + float2(cosLat * sin(dl), -(u.rCosLat * sinLat - u.rSinLat * cosLat * cos(dl))) * (180.0 / M_PI_F) * u.rScale;
    float2 rsize = float2(region.get_width(), region.get_height());
    float2 rgx = dfdx(rt), rgy = dfdy(rt);
    float regionTexels = min(length(rgx), length(rgy));
    bool inRegion = u.hasRegion != 0 && cosC > 0.02 && all(rt > 2.0) && all(rt < rsize - 2.0) &&
                    (regionTexels >= 0.99 || regionTexels >= worldTexels);
    float4 picture = inRegion ? pictureAt(region, rt / rsize, rgx / rsize, rgy / rsize, regionHw, regionOne)
                              : pictureAt(world, uv, gx, gy, worldHw, worldOne);
    float4 c = u.background;
    if (rho >= 1.0) {  // the air: the river's colour from the rim, fading out by 1.07 of the radius
        float a = u.air.a * (1.0 - clamp((rho - 1.0) / 0.07, 0.0, 1.0));
        c = float4(u.air.rgb * a + c.rgb * (1.0 - a), 1.0);
    } else {
        // The ocean, lit: drawBase's gradient from a point up and left (0.35 of the radius each way), radius 0, to the disc.
        float2 q = float2(X, Y) - float2(-0.35, 0.35), dd = float2(0.35, -0.35);
        float a2 = dot(dd, dd) - 1.0, qd = dot(q, dd);
        float t = clamp((qd - sqrt(max(0.0, qd * qd - a2 * dot(q, q)))) / a2, 0.0, 1.0);
        float3 sea = t < 0.5 ? mix(u.oceanLit.rgb, u.ocean.rgb, t * 2.0) : mix(u.ocean.rgb, u.oceanShade.rgb, t * 2.0 - 1.0);
        c = picture + float4(sea, 1.0) * (1.0 - picture.a);
        float e = u.edge * clamp((rho - 0.72) / 0.28, 0.0, 1.0);  // the edge's shadow, from 0.72 of the radius
        c = float4(c.rgb * (1.0 - e), 1.0);
    }
    if (u.night > 0.5) {
        float lum = dot(c.rgb, float3(0.2126, 0.7152, 0.0722));
        c = float4(min(1.0, lum * 1.15), lum * 0.10, lum * 0.06, 1.0);
    }
    return c;
}
)";

// The shader's numbers, laid out as its Turn.
struct TurnUniforms {
    simd_float4 background, oceanLit, ocean, oceanShade, air;
    simd_float2 centre;
    float radius, sinLat, cosLat, lon0, edge, night;
    float rSinLat, rCosLat, rLon0;
    simd_float2 rScale, rOffset;
    int hasRegion;
};

// The GPU's parts, made once a process: no device when Metal isn't there (the gesture then draws the layers at each step).
struct TurnGpu {
    id<MTLDevice> device = nil;
    id<MTLCommandQueue> queue = nil;
    id<MTLRenderPipelineState> pipeline = nil;
    id<MTLSamplerState> worldHw = nil, worldOne = nil, regionHw = nil, regionOne = nil;
    id<MTLTexture> none = nil;  // a texel, bound when there is no region
};

TurnGpu &gpu() {
    static TurnGpu g;
    static bool tried = false;
    if (tried) return g;
    tried = true;
    id<MTLDevice> device = MTLCreateSystemDefaultDevice();
    if (!device) return g;
    NSError *error = nil;
    id<MTLLibrary> library = [device newLibraryWithSource:@(kShader) options:nil error:&error];
    if (!library) return g;
    MTLRenderPipelineDescriptor *pd = [MTLRenderPipelineDescriptor new];
    pd.vertexFunction = [library newFunctionWithName:@"turnVertex"];
    pd.fragmentFunction = [library newFunctionWithName:@"turnFragment"];
    pd.colorAttachments[0].pixelFormat = MTLPixelFormatBGRA8Unorm;
    id<MTLRenderPipelineState> pipeline = [device newRenderPipelineStateWithDescriptor:pd error:&error];
    if (!pipeline) return g;
    // Each picture's two: trilinear and anisotropic (the picture squeezed toward the rim and the poles), and one level's four texels
    // (Catmull-Rom's reads); round the world east and west for the world's, held at the edges for the region's.
    auto sampler = [&](bool hw, bool world) {
        MTLSamplerDescriptor *sd = [MTLSamplerDescriptor new];
        sd.minFilter = sd.magFilter = MTLSamplerMinMagFilterLinear;
        sd.mipFilter = hw ? MTLSamplerMipFilterLinear : MTLSamplerMipFilterNearest;
        sd.sAddressMode = world ? MTLSamplerAddressModeRepeat : MTLSamplerAddressModeClampToEdge;
        sd.tAddressMode = MTLSamplerAddressModeClampToEdge;
        if (hw) sd.maxAnisotropy = 8;
        return [device newSamplerStateWithDescriptor:sd];
    };
    MTLTextureDescriptor *td = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatBGRA8Unorm width:1 height:1 mipmapped:NO];
    td.usage = MTLTextureUsageShaderRead;
    g.none = [device newTextureWithDescriptor:td];
    g.device = device, g.queue = [device newCommandQueue], g.pipeline = pipeline;
    g.worldHw = sampler(true, true), g.worldOne = sampler(false, true), g.regionHw = sampler(true, false), g.regionOne = sampler(false, false);
    return g;
}

// For the tests' and the benchmark's hooks: the tiles' and the slices' times since they were last read (ms), the last step's GPU time
// (ms).
std::vector<double> gTileTimes, gSliceTimes;
NSString *gShort = @"";  // the last point the coverage found short (view points, which part, each picture's texels a pixel)
std::atomic<double> gGpuMs{0};

simd_float4 colour(unsigned hex, float a = 1) {
    return simd_make_float4(((hex >> 16) & 0xFF) / 255.0f, ((hex >> 8) & 0xFF) / 255.0f, (hex & 0xFF) / 255.0f, a);
}

double nowSeconds() { return (double)clock_gettime_nsec_np(CLOCK_UPTIME_RAW) / 1e9; }

}  // namespace

// A picture of the map's features and what it was drawn for.
@interface ADIFMapTurnPicture : NSObject
@property(nonatomic, strong) id<MTLTexture> texture;
@property(nonatomic) BOOL region;                           // the region's (the globe's projection), else the world's (Equirectangular)
@property(nonatomic) uint64_t generation, logGeneration;   // _turnGeneration and _turnLogGeneration when it was begun
@property(nonatomic) int palette;
@property(nonatomic) long sky;                              // the day and night's ten minutes it was drawn for (when shown)
@property(nonatomic) CGFloat scale;                         // the window's backing scale
@property(nonatomic, copy) NSString *space;                  // and its colour space's name
@property(nonatomic) double zoom;                           // the zoom whose detail and sizes it draws (the world's: at most the view's)
@property(nonatomic) double ppu;                            // the points a plane unit takes at that zoom (a degree of arc, the disc's middle)
@property(nonatomic) double lat, lon;                       // the region's: where the globe was turned
@property(nonatomic) NSRect area;                           // the region's: the view's points it covers
@property(nonatomic) NSSize viewSize;                       // the region's: the view's size then
@property(nonatomic) double density;                        // texels a point (the world's: a point of the view's at its zoom)
@property(nonatomic) int next, columns, rows;               // while drawn: the next tile, and the tiles across and down
@end

@implementation ADIFMapTurnPicture
@end

// The turn's view, its pictures and the one being drawn, and the last frame's numbers.
@interface ADIFMapTurn : NSObject
@property(nonatomic, strong) NSView *view;              // layer-hosting; its root a plain layer, the Metal layer under it
@property(nonatomic, strong) CAMetalLayer *metal;       // hidden but while a gesture turns the globe
@property(nonatomic, strong) ADIFMapTurnPicture *world, *region, *drawing;
@property(nonatomic) double shownLat, shownLon, shownRadius;  // the last frame's: where the globe was turned, the disc's radius (points)
@property(nonatomic) NSPoint shownCentre;                // and its centre, in the view
@property(nonatomic) BOOL shownRegion;                   // and whether the region's picture was bound
@end

@implementation ADIFMapTurn {
@public
    std::shared_ptr<ReliefShown> relief;  // the region's drawing's own terrain (the view's own kept as it is)
}
@end

// The turn's view: the pointer passes through it to the map.
@interface ADIFMapTurnView : NSView
@end

@implementation ADIFMapTurnView
- (NSView *)hitTest:(NSPoint)point {
    return nil;
}
@end

@implementation ADIFMapView (Turn)

- (NSRect)partsArea {
    return _drawingTurn ? _turnArea : self.bounds;
}

- (ADIFMapTurn *)turn {
    if (_turn) return (ADIFMapTurn *)_turn;
    TurnGpu &g = gpu();
    if (!g.device) return nil;
    ADIFMapTurn *t = [ADIFMapTurn new];
    ADIFMapTurnView *view = [[ADIFMapTurnView alloc] initWithFrame:_pictureFrame.bounds];
    view.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
    view.identifier = @"map.turn";
    CAMetalLayer *metal = [CAMetalLayer layer];
    metal.device = g.device;
    metal.pixelFormat = MTLPixelFormatBGRA8Unorm;
    metal.opaque = YES;
    metal.presentsWithTransaction = YES;  // a step's picture shown in the run loop's commit, with the rest of the window's changes
    metal.maximumDrawableCount = 2;
    metal.anchorPoint = CGPointZero;
    metal.hidden = YES;
    metal.actions = @{@"hidden" : NSNull.null, @"bounds" : NSNull.null, @"position" : NSNull.null, @"contents" : NSNull.null};
    // A layer-hosting view's root is shown again by AppKit when a view it is in is shown: the Metal layer is shown and hidden under it.
    view.layer = [CALayer layer];
    view.wantsLayer = YES;
    [view.layer addSublayer:metal];
    [_pictureFrame addSubview:view positioned:NSWindowAbove relativeTo:_marksMove];  // over the surface and the marks
    t.view = view, t.metal = metal;
    _turn = t;
    return t;
}

- (CGFloat)turnScale {
    return self.window.backingScaleFactor > 0 ? self.window.backingScaleFactor : 2;
}

// The colour space the pictures are drawn in and shown in: the window's, as the layers draw and blend their translucent fills in it
// (an sRGB picture showed the worked areas' fills a shade apart: measured, report h8m2c section 3b); sRGB without one.
- (CGColorSpaceRef)turnSpace {
    static CGColorSpaceRef srgb = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGColorSpaceRef space = self.window.colorSpace.CGColorSpace;
    return space && CGColorSpaceGetModel(space) == kCGColorSpaceModelRGB ? space : srgb;
}

- (NSString *)turnSpaceName {
    CFStringRef name = CGColorSpaceCopyName([self turnSpace]);
    return name ? (__bridge_transfer NSString *)name : @"";
}

- (long)skyNow {
    return _look.dayNight || _look.greyLine ? (long)std::floor([self sunSeconds] / 600) : 0;
}

#pragma mark - What the pictures show

// The world's width for the view as it is: kWorldHeadroom times the disc's middle's device pixels round the world.
- (int)worldWidthNow {
    double need = [self ppu] * [self turnScale] * 360 * kWorldHeadroom;
    return std::clamp((int)std::ceil(need / 512) * 512, kWorldLeast, kWorldMost);
}

// Whether a picture shows the Map's look now, and (`log`) its log. A picture behind the log (a QSO added, the document reloaded) is
// still shown while the globe turns, its end drawn sharp as ever: so editing the log with the globe shown doesn't draw it again after
// every change. It is drawn again ahead when the pointer rests over the map.
- (BOOL)turnPicture:(ADIFMapTurnPicture *)p showsLookWithLog:(BOOL)log {
    return p.texture && p.generation == _turnGeneration && (!log || p.logGeneration == _turnLogGeneration) && p.palette == _look.palette &&
           p.scale == [self turnScale] && p.sky == [self skyNow] && [p.space isEqualToString:[self turnSpaceName]];
}

// Whether the world's picture suits the zoom: it holds the disc's middle (or is as wide as it gets), and is no more than twice as wide
// as the zoom would draw it (its memory let go of when zoomed out).
- (BOOL)worldSuitsZoom:(ADIFMapTurnPicture *)p {
    if (!p.texture) return NO;
    int width = (int)p.texture.width, want = [self worldWidthNow];
    double need = [self ppu] * [self turnScale] * 360 * kLeastTexels;
    return (width >= need || width >= kWorldMost) && (width <= 2 * want || width <= kWorldLeast);
}

// Whether the region's picture is the one for the view as it is (where it is turned, its zoom and its size).
- (BOOL)regionSuitsView:(ADIFMapTurnPicture *)p {
    return p.texture && p.lat == _pr.centerLat() && p.lon == _pr.centerLon() && p.ppu == [self ppu] && NSEqualSizes(p.viewSize, self.bounds.size);
}

// Whether the view shows the disc's rim (past kInner of its radius), where the world's picture shows what the region's can't (the far
// side a turn brings round): else only the region's is drawn.
- (BOOL)worldNeeded {
    NSRect b = self.bounds;
    NSPoint m = [self planeToView:0 y:0];
    double far = std::hypot(std::max(m.x - NSMinX(b), NSMaxX(b) - m.x), std::max(m.y - NSMinY(b), NSMaxY(b) - m.y));
    return far > kInner * 180 / M_PI * [self ppu];
}

- (BOOL)pointerIsOverMap {
    return std::isfinite(_pointer.x) && NSPointInRect(_pointer, self.bounds);
}

#pragma mark - Coverage

// The texels a device pixel of the view takes at view point `p` in each picture (the lesser of across and down: how far apart the
// texels it shows are), 0 where it shows none; as the shader works them out.
- (void)texelsAt:(NSPoint)p world:(double *)world region:(double *)region {
    ADIFMapTurn *t = (ADIFMapTurn *)_turn;
    *world = *region = 0;
    double px = 1 / [self turnScale];
    double lon[3], lat[3];
    NSPoint at[3] = {p, NSMakePoint(p.x + px, p.y), NSMakePoint(p.x, p.y - px)};
    for (int i = 0; i < 3; ++i) {
        double x, y;
        [self viewToPlane:at[i] x:&x y:&y];
        if (!_pr.inverse(x, y, &lon[i], &lat[i])) return;
    }
    auto texels = [&](auto place, double *out) {
        double u[3], v[3];
        for (int i = 0; i < 3; ++i)
            if (!place(lon[i], lat[i], &u[i], &v[i])) return;
        auto apart = [&](int i) { return std::hypot(u[i] - u[0], v[i] - v[0]); };
        *out = std::min(apart(1), apart(2));
    };
    if (ADIFMapTurnPicture *w = t.world; w.texture && [self turnPicture:w showsLookWithLog:NO]) {
        double W = (double)w.texture.width, H = (double)w.texture.height, lon0 = lon[0];
        texels(
            [&](double lo, double la, double *u, double *v) {
                double d = std::remainder(lo - lon0, 360.0);  // round the world: the nearer way
                *u = (lon0 + d + 180) / 360 * W, *v = (90 - la) / 180 * H;
                return true;
            },
            world);
    }
    if (ADIFMapTurnPicture *r = t.region; r.texture && [self turnPicture:r showsLookWithLog:NO]) {
        adif::Projector turned(adif::Projection::Globe, r.lat, r.lon);
        double W = (double)r.texture.width, H = (double)r.texture.height;
        NSPoint mid = NSMakePoint(r.viewSize.width / 2 - NSMinX(r.area), r.viewSize.height / 2 - NSMinY(r.area));
        texels(
            [&](double lo, double la, double *u, double *v) {
                double x, y;
                if (!turned.forward(lo, la, &x, &y)) return false;
                *u = (mid.x + x * r.ppu) * r.density, *v = H - (mid.y + y * r.ppu) * r.density;
                return *u > 2 && *u < W - 2 && *v > 2 && *v < H - 2;
            },
            region);
    }
}

- (BOOL)turnCovers {
    return [self turnCoversBy:1];
}

- (BOOL)turnCoversBy:(double)margin {
    ADIFMapTurn *t = (ADIFMapTurn *)_turn;
    if (!t || ![self globe] || !self.window) return NO;
    NSRect b = self.bounds;
    NSPoint middle = [self planeToView:0 y:0];
    double radius = 180 / M_PI * [self ppu];
    // Points over the view, 13 across and 9 down, and its middle: those on the disc (short of its rim, where the turn shows the air).
    std::vector<NSPoint> points{NSMakePoint(NSMidX(b), NSMidY(b))};
    for (int j = 0; j < 9; ++j)
        for (int i = 0; i < 13; ++i) points.push_back(NSMakePoint(NSMinX(b) + NSWidth(b) * (i + 0.5) / 13, NSMinY(b) + NSHeight(b) * (j + 0.5) / 9));
    for (NSPoint p : points) {
        if (std::hypot(p.x - middle.x, p.y - middle.y) > radius * 0.985) continue;
        double world, region;
        [self texelsAt:p world:&world region:&region];
        bool inner = std::hypot(p.x - middle.x, p.y - middle.y) <= radius * kInner;
        if ((inner ? region : std::max(world, region)) < (inner ? kLeastTexels : kRimTexels) * margin) {
            gShort = [NSString stringWithFormat:@"%.0f %.0f %@: world %.2f, region %.2f", p.x, p.y, inner ? @"inner" : @"rim", world, region];
            return NO;
        }
    }
    return YES;
}

#pragma mark - Drawing a picture

// A tile of a picture: the turned layers' parts drawn into a bitmap of their own, by day and unlit, the background and the ocean left
// clear for the shader; the world's in the Equirectangular projection with its own kept drawing, the region's in the view's own (its
// kept drawing shared, its terrain sampled apart); then copied into the texture. What the parts leave for the view's own frames is kept.
- (void)drawTurnTile:(ADIFMapTurnPicture *)p turn:(ADIFMapTurn *)t left:(int)left top:(int)top width:(int)tw height:(int)th {
    CGContextRef bitmap = CGBitmapContextCreate(nullptr, (size_t)tw, (size_t)th, 8, (size_t)tw * 4, [self turnSpace],
                                                kCGImageAlphaPremultipliedFirst | kCGBitmapByteOrder32Little);
    if (!bitmap) return;
    CGContextScaleCTM(bitmap, p.density, p.density);  // the parts' sizes in points, as on the screen
    NSRect area = NSMakeRect(0, 0, tw / p.density, th / p.density);
    double tileX = left / p.density, tileY = ((double)p.texture.height - top - th) / p.density;  // its lower left in the picture's points
    adif::Projector view = _pr;
    std::shared_ptr<MapCaches> caches = _caches;
    std::shared_ptr<ReliefShown> relief = _reliefShown;
    std::vector<bool> entityDot = _entityDot;
    BOOL osmDrawn = _osmDrawn, drawingOne = _drawingOne;
    int osmZoom = _osmZoom;
    NSRect frameArea = _frameArea;
    double zoom = _zoom;
    mapview::ViewTransform xf;
    if (p.region) {
        _reliefShown = t->relief;
        NSRect b = self.bounds;
        xf = {NSMidX(b) - NSMinX(p.area) - tileX, NSMidY(b) - NSMinY(p.area) - tileY, _cx, _cy, p.ppu};
    } else {
        _pr = adif::Projector(adif::Projection::Equirectangular);
        if (!_turnCaches) _turnCaches = std::make_shared<MapCaches>();
        _caches = _turnCaches, _zoom = p.zoom;
        double cx = -180 + (tileX + NSWidth(area) / 2) / p.ppu, cy = -90 + (tileY + NSHeight(area) / 2) / p.ppu;
        xf = {NSMidX(area), NSMidY(area), cx, cy, p.ppu};
    }
    _drawingTurn = YES, _drawingOne = YES, _turnArea = area;  // the map layer draws the base map itself, as one drawing of it all does
    [NSGraphicsContext saveGraphicsState];
    NSGraphicsContext.currentContext = [NSGraphicsContext graphicsContextWithCGContext:bitmap flipped:NO];
    [self drawLayers:kTurnedLayers in:area transform:xf];
    [NSGraphicsContext restoreGraphicsState];
    if (p.region) t->relief = _reliefShown;
    _pr = view, _caches = caches, _reliefShown = relief, _entityDot = entityDot, _osmDrawn = osmDrawn, _osmZoom = osmZoom;
    _frameArea = frameArea, _zoom = zoom;
    _drawingTurn = NO, _drawingOne = drawingOne;
    [p.texture replaceRegion:MTLRegionMake2D((NSUInteger)left, (NSUInteger)top, (NSUInteger)tw, (NSUInteger)th)
                 mipmapLevel:0
                   withBytes:CGBitmapContextGetData(bitmap)
                 bytesPerRow:(NSUInteger)tw * 4];
    CGContextRelease(bitmap);
}

// A picture begun for the view as it is: its texture made (drawn tile by tile), its key the Map's now. Nil when there is no room.
- (ADIFMapTurnPicture *)beginTurnPicture:(BOOL)region {
    TurnGpu &g = gpu();
    ADIFMapTurnPicture *p = [ADIFMapTurnPicture new];
    p.region = region, p.generation = _turnGeneration, p.logGeneration = _turnLogGeneration, p.palette = _look.palette;
    p.scale = [self turnScale], p.space = [self turnSpaceName], p.sky = [self skyNow], p.zoom = _zoom, p.ppu = [self ppu];
    int width, height;
    if (region) {
        NSRect b = self.bounds;
        NSPoint middle = [self planeToView:0 y:0];
        double radius = 180 / M_PI * p.ppu;
        NSRect disc = NSMakeRect(middle.x - radius, middle.y - radius, 2 * radius, 2 * radius);
        NSRect area = NSIntersectionRect(NSInsetRect(b, -kRegionMargin, -kRegionMargin), disc);
        if (NSIsEmptyRect(area)) return nil;
        area = NSMakeRect(std::floor(NSMinX(area)), std::floor(NSMinY(area)), std::ceil(NSWidth(area)), std::ceil(NSHeight(area)));
        p.lat = _pr.centerLat(), p.lon = _pr.centerLon(), p.viewSize = b.size, p.density = p.scale * kRegionDensity, p.area = area;
        width = (int)std::ceil(NSWidth(area) * p.density), height = (int)std::ceil(NSHeight(area) * p.density);
        if (width > 16384 || height > 16384) return nil;  // Metal's largest on this GPU family (report h8m2c, "Apple facts used")
    } else {
        // Drawn as the view draws it at its zoom when its width holds that (its sizes in points the view's); else (the region's zoom) at
        // the zoom it holds, a texel a device pixel, below the region's.
        width = [self worldWidthNow], height = width / 2;
        double ppu = std::min(p.ppu, width / (360 * p.scale));
        p.zoom = _zoom * ppu / p.ppu, p.ppu = ppu, p.density = width / (360 * ppu);
    }
    MTLTextureDescriptor *td = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatBGRA8Unorm
                                                                                  width:(NSUInteger)width
                                                                                 height:(NSUInteger)height
                                                                              mipmapped:YES];
    td.usage = MTLTextureUsageShaderRead;
    // Shared on Apple's GPUs; Managed on the others, where a texture can't be shared (Apple's "Optimizing texture data", read 2026-11-24).
    td.storageMode = [g.device supportsFamily:MTLGPUFamilyApple1] ? MTLStorageModeShared : MTLStorageModeManaged;
    p.texture = [g.device newTextureWithDescriptor:td];
    if (!p.texture) return nil;
    p.columns = (width + kTile - 1) / kTile, p.rows = (height + kTile - 1) / kTile;
    return p;
}

// Tiles of the picture being drawn, until `deadline` (one at least); done, its mipmaps made and it put in its place. YES when done.
- (BOOL)drawTurnTiles:(ADIFMapTurn *)t until:(double)deadline {
    ADIFMapTurnPicture *p = t.drawing;
    // The parts' own intervals (layer.map among them) not told to the timing hook: they are this picture's, not a frame's.
    mapview::TimingHook hook = mapview::timingHook;
    mapview::timingHook = nullptr;
    int count = p.columns * p.rows, width = (int)p.texture.width, height = (int)p.texture.height;
    while (p.next < count) {
        double t0 = nowSeconds();
        int left = p.next % p.columns * kTile, top = p.next / p.columns * kTile;
        [self drawTurnTile:p turn:t left:left top:top width:std::min(kTile, width - left) height:std::min(kTile, height - top)];
        gTileTimes.push_back((nowSeconds() - t0) * 1000);
        p.next = p.next + 1;
        if (nowSeconds() >= deadline) break;
    }
    mapview::timingHook = hook;
    if (p.next < count) return NO;
    TurnGpu &g = gpu();
    id<MTLCommandBuffer> cb = [g.queue commandBuffer];  // the mipmaps, on the GPU, before the first step's drawing (one queue)
    id<MTLBlitCommandEncoder> blit = [cb blitCommandEncoder];
    [blit generateMipmapsForTexture:p.texture];
    [blit endEncoding];
    [cb commit];
    if (p.region) t.region = p;
    else t.world = p;
    t.drawing = nil;
    return YES;
}

#pragma mark - Made ahead

// What a gesture would show, made ahead when the Map has been still a moment after drawing: on the globe the world's picture if it is
// behind (the look; the log only with the pointer over the map, its gesture likely) or doesn't suit the zoom, then the region's if
// the zoom needs it and it isn't the view's; begun here, drawn a slice at a time (makeTurnSlice). Off the globe, their memory let go.
- (void)prepareGestureParts {
    ADIF_ASSERT_MAIN("the globe's turn's pictures made ahead");
    ADIFMapTurn *t = (ADIFMapTurn *)_turn;
    if (![self globe]) {
        if (t) t.world = t.region = t.drawing = nil, t->relief.reset();
        _turnCaches.reset();
        return;
    }
    if (self.gesturing || !self.window || self.isHiddenOrHasHiddenAncestor || NSIsEmptyRect(self.bounds)) return;
    if (t.drawing) return [self turnSliceLater];  // one under way (left off for a gesture): carried on, or begun again if it is behind
    if (!t) t = [self turn];
    if (!t) return;
    BOOL log = [self pointerIsOverMap];
    ADIFMapTurnPicture *want = nil;
    if (![self turnPicture:t.region showsLookWithLog:log] || ![self regionSuitsView:t.region]) want = [self beginTurnPicture:YES];
    else if ([self worldNeeded] && (![self turnPicture:t.world showsLookWithLog:log] || ![self worldSuitsZoom:t.world]))
        want = [self beginTurnPicture:NO];
    else if (![self worldNeeded] && t.world) t.world = nil, _turnCaches.reset();  // zoomed in past the rim: its memory let go
    if (!want) return;
    // A picture of the same kind behind the look is no use while the new one is drawn: let go now (its memory with it).
    if (want.region && ![self turnPicture:t.region showsLookWithLog:NO]) t.region = nil;
    if (!want.region && ![self turnPicture:t.world showsLookWithLog:NO]) t.world = nil;
    t.drawing = want;
    [self turnSliceLater];
}

// The next slice in a later turn of the run loop, in its default mode (never inside a menu's or a drag's tracking): one at a time.
- (void)turnSliceLater {
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(makeTurnSlice) object:nil];
    [self performSelector:@selector(makeTurnSlice) withObject:nil afterDelay:0 inModes:@[ NSDefaultRunLoopMode ]];
}

// A slice of the picture being drawn, then the next; none during a gesture, or when what it is drawn for changed (begun again a moment
// after the Map is next still).
- (void)makeTurnSlice {
    ADIFMapTurn *t = (ADIFMapTurn *)_turn;
    ADIFMapTurnPicture *p = t.drawing;
    if (!p || self.gesturing || !self.window || self.isHiddenOrHasHiddenAncestor || ![self globe]) return;
    BOOL same = p.generation == _turnGeneration && p.palette == _look.palette && p.scale == [self turnScale] && p.sky == [self skyNow] &&
                [p.space isEqualToString:[self turnSpaceName]] && (!p.region || [self regionSuitsView:p]);
    if (!same) {
        t.drawing = nil;
        return [self gestureWillComeLater];
    }
    double start = nowSeconds();
    BOOL done = [self drawTurnTiles:t until:start + kSliceBudget];
    gSliceTimes.push_back((nowSeconds() - start) * 1000);
    if (!done) return [self turnSliceLater];
    [self performSelector:@selector(prepareGestureParts) withObject:nil afterDelay:0 inModes:@[ NSDefaultRunLoopMode ]];  // the next one
}

- (void)gestureWillComeLater {
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(prepareGestureParts) object:nil];
    [self performSelector:@selector(prepareGestureParts) withObject:nil afterDelay:0.3];
}

- (BOOL)gesturePartsBehind {
    if (self.gesturing || !self.window || ![self globe] || !gpu().device) return NO;
    ADIFMapTurn *t = (ADIFMapTurn *)_turn;
    if (t.drawing) return YES;
    if (![self turnPicture:t.region showsLookWithLog:YES] || ![self regionSuitsView:t.region]) return YES;
    return [self worldNeeded] && (![self turnPicture:t.world showsLookWithLog:YES] || ![self worldSuitsZoom:t.world]);
}

#pragma mark - The turn

- (BOOL)beginTurn {
    ADIF_ASSERT_MAIN("the globe's turn begun");
    ADIFMapTurn *t = (ADIFMapTurn *)_turn;
    if (!t || NSIsEmptyRect(self.bounds) || !self.window || ![self turnCovers]) return NO;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    t.metal.frame = _pictureFrame.bounds;
    t.metal.contentsScale = [self turnScale];
    t.metal.colorspace = [self turnSpace];  // the pictures' (the window's: blended there as the layers are)
    t.metal.hidden = NO;
    [CATransaction commit];
    [self showTurn];
    return YES;
}

- (void)showTurn {
    MAP_INTERVAL("turnStep");
    ADIFMapTurn *t = (ADIFMapTurn *)_turn;
    TurnGpu &g = gpu();
    ADIFMapTurnPicture *world = t.world, *region = t.region;
    if ((!world.texture && !region.texture) || t.metal.hidden) return;
    NSRect b = self.bounds;
    CGFloat scale = t.metal.contentsScale;
    CGSize size = CGSizeMake(std::round(NSWidth(b) * scale), std::round(NSHeight(b) * scale));
    if (size.width < 1 || size.height < 1) return;
    if (!CGSizeEqualToSize(t.metal.drawableSize, size)) t.metal.drawableSize = size;
    id<CAMetalDrawable> drawable = [t.metal nextDrawable];
    if (!drawable) return;
    const MapPalette &pal = paletteAt(_look.palette);
    simd_float4 sea = colour(pal.ocean);
    TurnUniforms u{};
    u.background = colour(pal.background);
    u.ocean = sea;
    u.oceanLit = sea + (simd_make_float4(1, 1, 1, 1) - sea) * 0.22f;  // drawBase's: blended 0.22 with white, 0.3 with black
    u.oceanShade = sea * 0.7f;
    u.air = colour(pal.river, pal.dark ? 0.45f : 0.35f);
    NSPoint middle = [self planeToView:0 y:0];
    u.centre = simd_make_float2((float)(middle.x * scale), (float)((NSHeight(b) - middle.y) * scale));
    u.radius = (float)(180 / M_PI * [self ppu] * scale);
    double lat = _pr.centerLat() * M_PI / 180;
    u.sinLat = (float)std::sin(lat), u.cosLat = (float)std::cos(lat), u.lon0 = (float)(_pr.centerLon() * M_PI / 180);
    u.edge = pal.dark ? 0.38f : 0.18f;
    u.night = pal.night ? 1 : 0;
    // The region's texel from its plane (x, y): its point (the area's lower left at 0, 0) at its density, rows from the top.
    BOOL hasRegion = region.texture && [self turnPicture:region showsLookWithLog:NO];
    if (hasRegion) {
        double rl = region.lat * M_PI / 180;
        u.rSinLat = (float)std::sin(rl), u.rCosLat = (float)std::cos(rl), u.rLon0 = (float)(region.lon * M_PI / 180);
        NSPoint mid = NSMakePoint(region.viewSize.width / 2 - NSMinX(region.area), region.viewSize.height / 2 - NSMinY(region.area));
        u.rScale = simd_make_float2((float)(region.ppu * region.density), (float)(region.ppu * region.density));
        u.rOffset = simd_make_float2((float)(mid.x * region.density), (float)(region.texture.height - mid.y * region.density));
        u.hasRegion = 1;
    }
    t.shownLat = _pr.centerLat(), t.shownLon = _pr.centerLon(), t.shownRadius = 180 / M_PI * [self ppu], t.shownCentre = middle;
    t.shownRegion = hasRegion;
    id<MTLCommandBuffer> cb = [g.queue commandBuffer];
    MTLRenderPassDescriptor *pass = [MTLRenderPassDescriptor renderPassDescriptor];
    pass.colorAttachments[0].texture = drawable.texture;
    pass.colorAttachments[0].loadAction = MTLLoadActionDontCare;  // every pixel drawn
    pass.colorAttachments[0].storeAction = MTLStoreActionStore;
    id<MTLRenderCommandEncoder> encoder = [cb renderCommandEncoderWithDescriptor:pass];
    [encoder setRenderPipelineState:g.pipeline];
    [encoder setFragmentBytes:&u length:sizeof u atIndex:0];
    [encoder setFragmentTexture:world.texture ?: g.none atIndex:0];
    [encoder setFragmentTexture:hasRegion ? region.texture : g.none atIndex:1];
    [encoder setFragmentSamplerState:g.worldHw atIndex:0];
    [encoder setFragmentSamplerState:g.worldOne atIndex:1];
    [encoder setFragmentSamplerState:g.regionHw atIndex:2];
    [encoder setFragmentSamplerState:g.regionOne atIndex:3];
    [encoder drawPrimitives:MTLPrimitiveTypeTriangle vertexStart:0 vertexCount:3];
    [encoder endEncoding];
    [cb addCompletedHandler:^(id<MTLCommandBuffer> done) { gGpuMs = (done.GPUEndTime - done.GPUStartTime) * 1000; }];
    [cb commit];
    [cb waitUntilScheduled];  // presentsWithTransaction: scheduled, then presented, shown in the run loop's commit
    [drawable present];
}

- (void)endTurn {
    ADIFMapTurn *t = (ADIFMapTurn *)_turn;
    if (!t || t.metal.hidden) return;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    t.metal.hidden = YES;
    [CATransaction commit];
}

#pragma mark - For the tests

- (NSString *)turnForTests {
    ADIFMapTurn *t = (ADIFMapTurn *)_turn;
    if (!t) return @"none";
    auto size = [](ADIFMapTurnPicture *p) {
        return p.texture ? [NSString stringWithFormat:@"%lux%lu", (unsigned long)p.texture.width, (unsigned long)p.texture.height] : @"none";
    };
    NSString *drawing = t.drawing ? [NSString stringWithFormat:@"%@ %d of %d", size(t.drawing), t.drawing.next, t.drawing.columns * t.drawing.rows] : @"none";
    return [NSString stringWithFormat:@"shown %d, picture %@, region %@, drawing %@, last frame: turned to %.6f %.6f, radius %.4f, centre "
                                      @"%.4f %.4f, region %d; covers %d (last short: %@); gpu %.3f ms",
                                      !t.metal.hidden, size(t.world), size(t.region), drawing, t.shownLat, t.shownLon, t.shownRadius,
                                      t.shownCentre.x, t.shownCentre.y, t.shownRegion, [self turnCovers], gShort, gGpuMs.load()];
}

// The pictures made now, every tile at once (for the harness, which waits for no run loop): what prepareGestureParts begins, to the end.
- (NSString *)makeTurnForTests {
    ADIFMapTurn *t = [self turn];
    if (!t) return @"no turn";
    double t0 = nowSeconds();
    gTileTimes.clear(), gSliceTimes.clear();
    std::vector<double> all;
    for (int k = 0; k < 3; ++k) {
        [self prepareGestureParts];
        while (t.drawing) [self drawTurnTiles:t until:0];
        all.insert(all.end(), gTileTimes.begin(), gTileTimes.end());
        gTileTimes.clear();
    }
    gTileTimes = all;
    double took = (nowSeconds() - t0) * 1000;
    return [NSString stringWithFormat:@"%.1f ms; %@", took, [self turnTilesForTests]];
}

// The turn's textures' memory (MB, Metal's allocatedSize: mipmaps and all): the world's, the region's and the one being drawn.
- (NSString *)turnStoresForTests {
    ADIFMapTurn *t = (ADIFMapTurn *)_turn;
    auto mb = [](ADIFMapTurnPicture *p) { return p.texture ? (double)p.texture.allocatedSize / 1048576.0 : 0.0; };
    return [NSString stringWithFormat:@"turn.world %.1f, turn.region %.1f, turn.drawing %.1f", mb(t.world), mb(t.region), mb(t.drawing)];
}

// The tiles' and the slices' times (ms) since this was last asked: how many, the median, the longest and the tiles' sum.
- (NSString *)turnTilesForTests {
    std::vector<double> v = gTileTimes, w = gSliceTimes;
    gTileTimes.clear(), gSliceTimes.clear();
    std::sort(v.begin(), v.end()), std::sort(w.begin(), w.end());
    return [NSString stringWithFormat:@"tiles %zu: median %.1f, longest %.1f, sum %.1f; slices %zu: median %.1f, longest %.1f", v.size(),
                                      v.empty() ? 0.0 : v[v.size() / 2], v.empty() ? 0.0 : v.back(), std::accumulate(v.begin(), v.end(), 0.0),
                                      w.size(), w.empty() ? 0.0 : w[w.size() / 2], w.empty() ? 0.0 : w.back()];
}

@end
