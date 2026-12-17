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
// Making: each picture is drawn in pieces, a few at a time in the run loop's default mode (makeTurnSlice: at most kSliceBudget a turn
// of the run loop, a piece at least, so an event waits for one slice at most): first the shapes its parts keep on the plane projected
// for its projection, a few at a time, then tiles, each split until it is a piece's work (drawTurnPieces). While the Map is still,
// both pictures; during a gesture on the globe, the region's again, round where the turn is heading (keepTurnAhead: from its last
// two steps, as far ahead as the last region took to make; round the view's middle when the gesture pauses), in slices of
// kGestureSlice between its steps, the turn going on from it once it is made and covers the view where the region shown doesn't
// (takeTurnAhead: the one it replaces kept, so a gesture that turns back takes it again). A step the pictures don't cover is drawn,
// sharp.
//
// Hosting:   a layer-hosting view in the picture's frame, over the marks' mover (MapGesture.mm), its Metal layer shown only while a
//            gesture turns the globe.
// Threading: the main thread; the GPU draws a step's frame from the textures and the numbers handed to it with the command buffer,
//            nothing of the Map's read off the main thread. The command buffer's completion handler (Metal's own thread) writes only
//            the step's GPU time, an atomic the tests' hook reads.
// Memory:    the world's picture at most kWorldMost x kWorldMost / 2 texels and the region's (the view and its margin at kRegionDensity
//            times its pixels), each with its mipmaps (a third more), BGRA 8 bits; while one is drawn again, the old one too until the
//            new one is done (during a gesture, the region made ahead beside the one shown, with a kept drawing of its own, let go at
//            the gesture's end); both let go when the globe isn't shown.
// See:       Panels/Map/MapLayerTable.h; Panels/Map/MapGesture.mm; docs/WINDOWING_ARCHITECTURE.md, G5.

#import "Panels/Map/MapView.h"
#import "Panels/Map/MapCaches.h"
#import "Panels/Map/MapLayerTable.h"
#import "Foundation/MainThread.h"

#import <Metal/Metal.h>
#import <QuartzCore/QuartzCore.h>
#include <simd/simd.h>

#include "adif_geo.h"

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
// Drawn in pieces: first the shapes the parts keep on the plane, projected a slice's time at a time (MapLayers.mm's keepShapesUntil:;
// all at once, the heavy layers' took over a second, report h8m2d), then tiles, from a grid kTile texels square, each split in four
// (down to kLeastTile) while it has more texels than the pieces so far drew in kPieceTime, or meets more than kItemsPerPiece of the
// worked land and areas (each drawn whole: at 0.25x, where the US is a hundred texels across, its 3,000 worked counties took 180 to
// 205 ms in one tile). Each tile draws its shapes cut to itself (MapCaches.h's cutPieces) and thinned to half its texel. As many
// pieces as fit in a slice: kSliceBudget a turn of the run loop while the Map is still, kGestureSlice between a gesture's steps (one
// piece at least). A picture's pieces are as large as its kind's pieces lately drew in kPieceTime (the fewest texels a recent piece's
// part of the map would take that long for, twice that allowed at each picture after it; the first ever kFirstPiece texels), and
// grow over cheap parts of the map (the ocean) to kPieceGrowth times that at most: begun at kTile, a quarter of the disc at 0.25x was
// one piece of 70 to 117 ms, each region made during a gesture began so again, and a tile of land after a run of the ocean's took as
// long (report h8m2d).
constexpr int kTile = 512, kLeastTile = 32;
constexpr double kFirstPiece = 128 * 128, kPieceGrowth = 8;
constexpr size_t kItemsPerPiece = 150;
constexpr double kSliceBudget = 0.006, kGestureSlice = 0.004, kPieceTime = 0.006;
// A gesture on the globe with no step this long (or twice the time between its last two) has paused: the region is made again round
// the view's middle.
constexpr double kTurnPause = 0.1;
// The sharpness kept: texels a device pixel at least inside this share of the disc's radius (60 degrees from its middle, foreshortened
// less than twice; a hundredth under one for rounding), and only from the region's picture, drawn in the view's own projection (the
// world's, Equirectangular, draws a border along a parallel as a curve where the globe draws a chord, and thins the strokes that run
// north and south: measured, report h8m2c section 3b); on the rim outside it, from either picture, magnified 1.1 times at most along
// the rim (across it the rim is foreshortened twice and more).
constexpr double kLeastTexels = 0.99, kInner = 0.866, kRimTexels = 0.9;

// The shader: a triangle over the drawable, each pixel the globe as drawBase draws it: the background and the air round the disc,
// the ocean lit from the upper left, the denser of the two pictures at the place there, the edge turning away into shadow. By Night
// it draws the Night palette's colours as they are: the picture's frame's filter, over the turn too, recolours them as it does the
// layers (MapPicture.mm), so the turn's first and last frames are recoloured as the frames drawn before and after them.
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
    float radius, sinLat, cosLat, lon0, edge;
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
    return c;
}
)";

// The shader's numbers, laid out as its Turn.
struct TurnUniforms {
    simd_float4 background, oceanLit, ocean, oceanShade, air;
    simd_float2 centre;
    float radius, sinLat, cosLat, lon0, edge;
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

// For the tests' and the benchmark's hooks: the pieces' and the slices' times since they were last read (ms), the last step's GPU time
// (ms), the regions made and given up during gestures (since the view was made), and a hook run after each slice (the harness's).
std::vector<double> gTileTimes, gSliceTimes;
size_t gAheadMade = 0, gAheadBegun = 0, gAheadDropped = 0;
void (^gAfterSlice)(void) = nil;
NSString *gShort = @"";  // the last point the coverage found short (view points, which part, each picture's texels a pixel)
std::atomic<double> gGpuMs{0};

simd_float4 colour(unsigned hex, float a = 1) {
    return simd_make_float4(((hex >> 16) & 0xFF) / 255.0f, ((hex >> 8) & 0xFF) / 255.0f, (hex & 0xFF) / 255.0f, a);
}

double nowSeconds() { return (double)clock_gettime_nsec_np(CLOCK_UPTIME_RAW) / 1e9; }

// Degrees of arc between two places (adif_geo.h's great circle, on its sphere of 6,371 km).
double arcBetween(double lat1, double lon1, double lat2, double lon2) {
    return adif::greatCircleKm(lat1, lon1, lat2, lon2) / 6371.0 * 180 / M_PI;
}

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
@property(nonatomic) BOOL ahead;                            // the region's, made during a gesture round where the turn is heading
// While drawn: its shapes kept on the plane (its first pieces), and the time its pieces took (ms); made: all of it drawn.
@property(nonatomic) BOOL prepared, made;
@property(nonatomic) double cost;
@end

@implementation ADIFMapTurnPicture {
@public
    std::vector<std::array<int, 4>> tiles;  // its tiles left to draw (left, top from the top, width, height; texels), the next last
    double texelsPerPiece;                  // as many as its pieces so far drew in kPieceTime
    double mostPerPiece;                    // and at most (kPieceGrowth times what it began at)
}
@end

// The turn's view, its pictures and the one being drawn, and the last frame's numbers.
@interface ADIFMapTurn : NSObject
@property(nonatomic, strong) NSView *view;              // layer-hosting; its root a plain layer, the Metal layer under it
@property(nonatomic, strong) CAMetalLayer *metal;       // hidden but while a gesture turns the globe
@property(nonatomic, strong) ADIFMapTurnPicture *world, *region, *drawing;
@property(nonatomic, strong) ADIFMapTurnPicture *ahead;  // the region's being made during a gesture
@property(nonatomic) double shownLat, shownLon, shownRadius;  // the last frame's: where the globe was turned, the disc's radius (points)
@property(nonatomic) NSPoint shownCentre;                // and its centre, in the view
@property(nonatomic) BOOL shownRegion;                   // and whether the region's picture was bound
@end

@implementation ADIFMapTurn {
@public
    std::shared_ptr<ReliefShown> relief;  // the region's drawing's own terrain (the view's own kept as it is)
    // The region's kept drawing (thinned to its texel: MapCaches.h), and a region's made ahead during a gesture, with its terrain (its
    // projection is turned elsewhere than the view's).
    std::shared_ptr<MapCaches> regionCaches, aheadCaches;
    std::shared_ptr<ReliefShown> aheadRelief;
    // The gesture's last two steps (where the globe was turned, and when), and what the last region took to make (ms of its pieces).
    double lastLat, lastLon, lastAt, lastPpu, prevLat, prevLon, prevAt, prevPpu;
    bool hasLast, hasPrev;
    double regionCost;
    double texelsLately[2];  // the region's and the world's: texels a piece lately drew in kPieceTime (0: none yet)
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
    // Three (Core Animation's own count): with two, a turn shown again after drawn steps found one held as the hidden layer's
    // contents and the other not yet given back, and its step waited for nextDrawable's timeout, a second (report h8m2d).
    metal.maximumDrawableCount = 3;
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

// The Map's drawing set for one of the turn's pictures, `draw` run, and the view's put back: the world's in the Equirectangular
// projection, the region's in the view's own (its terrain sampled apart) or, made ahead during a gesture, in the globe turned where the
// turn is heading (its terrain its own); each with a kept drawing of its own, its shapes thinned to half its texel (a picture of the
// whole disc at 0.25x drew every country's and county's every point, to no difference but its time: its pieces took 60 to 1,900 ms,
// report h8m2d). What the parts leave for the view's own frames is kept.
- (void)inTurnPicture:(ADIFMapTurnPicture *)p turn:(ADIFMapTurn *)t draw:(void(NS_NOESCAPE ^)(void))draw {
    adif::Projector view = _pr;
    std::shared_ptr<MapCaches> caches = _caches;
    std::shared_ptr<ReliefShown> relief = _reliefShown;
    std::vector<bool> entityDot = _entityDot;
    BOOL osmDrawn = _osmDrawn, drawingOne = _drawingOne;
    int osmZoom = _osmZoom;
    NSRect frameArea = _frameArea;
    double zoom = _zoom;
    double thin = 0.5 / (p.density * p.ppu);  // half a texel, in plane units
    auto own = [&](std::shared_ptr<MapCaches> &c) {
        if (!c || c->thin != thin) c = std::make_shared<MapCaches>(), c->thin = thin;
        return c;
    };
    if (p.region && p.ahead) {
        _pr = adif::Projector(adif::Projection::Globe, p.lat, p.lon);
        _caches = own(t->aheadCaches), _reliefShown = t->aheadRelief, _zoom = p.zoom;
    } else if (p.region) {
        _caches = own(t->regionCaches), _reliefShown = t->relief;
    } else {
        _pr = adif::Projector(adif::Projection::Equirectangular);
        _caches = own(_turnCaches), _zoom = p.zoom;
    }
    _drawingTurn = YES, _drawingOne = YES;  // the map layer draws the base map itself, as one drawing of it all does
    @autoreleasepool {  // a piece's own: what it made let go before the next piece of the slice, not when the run loop's turn ends
        draw();
    }
    if (p.region && p.ahead) t->aheadRelief = _reliefShown;
    else if (p.region) t->relief = _reliefShown;
    _pr = view, _caches = caches, _reliefShown = relief, _entityDot = entityDot, _osmDrawn = osmDrawn, _osmZoom = osmZoom;
    _frameArea = frameArea, _zoom = zoom;
    _drawingTurn = NO, _drawingOne = drawingOne;
}

// A tile's area (in its own points, its lower left at 0, 0) and the plane drawn into it.
- (mapview::ViewTransform)turnTile:(ADIFMapTurnPicture *)p left:(int)left top:(int)top width:(int)tw height:(int)th area:(NSRect *)area {
    *area = NSMakeRect(0, 0, tw / p.density, th / p.density);
    double tileX = left / p.density, tileY = ((double)p.texture.height - top - th) / p.density;  // its lower left in the picture's points
    if (p.region) {
        NSRect b = self.bounds;
        return {NSMidX(b) - NSMinX(p.area) - tileX, NSMidY(b) - NSMinY(p.area) - tileY, _cx, _cy, p.ppu};
    }
    double cx = -180 + (tileX + NSWidth(*area) / 2) / p.ppu, cy = -90 + (tileY + NSHeight(*area) / 2) / p.ppu;
    return {NSMidX(*area), NSMidY(*area), cx, cy, p.ppu};
}

// A tile of a picture: the turned layers' parts drawn into a bitmap of their own, by day and unlit, the background and the ocean left
// clear for the shader; then copied into the texture.
- (void)drawTurnTile:(ADIFMapTurnPicture *)p turn:(ADIFMapTurn *)t left:(int)left top:(int)top width:(int)tw height:(int)th {
    CGContextRef bitmap = CGBitmapContextCreate(nullptr, (size_t)tw, (size_t)th, 8, (size_t)tw * 4, [self turnSpace],
                                                kCGImageAlphaPremultipliedFirst | kCGBitmapByteOrder32Little);
    if (!bitmap) return;
    CGContextScaleCTM(bitmap, p.density, p.density);  // the parts' sizes in points, as on the screen
    NSRect area;
    mapview::ViewTransform xf = [self turnTile:p left:left top:top width:tw height:th area:&area];
    [self inTurnPicture:p
                   turn:t
                   draw:^{
                       _turnArea = area;
                       [NSGraphicsContext saveGraphicsState];
                       NSGraphicsContext.currentContext = [NSGraphicsContext graphicsContextWithCGContext:bitmap flipped:NO];
                       [self drawLayers:kTurnedLayers in:area transform:xf];
                       [NSGraphicsContext restoreGraphicsState];
                   }];
    [p.texture replaceRegion:MTLRegionMake2D((NSUInteger)left, (NSUInteger)top, (NSUInteger)tw, (NSUInteger)th)
                 mipmapLevel:0
                   withBytes:CGBitmapContextGetData(bitmap)
                 bytesPerRow:(NSUInteger)tw * 4];
    CGContextRelease(bitmap);
}

// A picture begun (its texture made, drawn piece by piece), its key the Map's now: the world's for the view as it is, or the region's
// for the globe turned to `lat`, `lon` (the view's middle, or ahead of it during a gesture). Nil when there is no room.
- (ADIFMapTurnPicture *)beginTurnPicture:(BOOL)region lat:(double)lat lon:(double)lon {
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
        p.lat = lat, p.lon = lon, p.viewSize = b.size, p.density = p.scale * kRegionDensity, p.area = area;
        p.ahead = self.gesturing || lat != _pr.centerLat() || lon != _pr.centerLon();  // during a gesture the view's own may move on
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
    for (int top = (height - 1) / kTile * kTile; top >= 0; top -= kTile)  // the grid, the first (top left) last: drawn first
        for (int left = (width - 1) / kTile * kTile; left >= 0; left -= kTile)
            p->tiles.push_back({left, top, std::min(kTile, width - left), std::min(kTile, height - top)});
    ADIFMapTurn *t = (ADIFMapTurn *)_turn;
    double *lately = t ? &t->texelsLately[region ? 0 : 1] : nullptr;
    p->texelsPerPiece = lately && *lately > 0 ? *lately : kFirstPiece;
    p->mostPerPiece = std::min((double)kTile * kTile, p->texelsPerPiece * kPieceGrowth);
    if (lately && *lately > 0) *lately = std::min((double)kTile * kTile, *lately * 2);  // what was dense lately may be past
    return p;
}

- (ADIFMapTurnPicture *)beginTurnPicture:(BOOL)region {
    return [self beginTurnPicture:region lat:_pr.centerLat() lon:_pr.centerLon()];
}

// Pieces of picture `p` until `deadline` (one at least), each about `piece` seconds: its shapes kept on the plane first, then its
// tiles; done, its mipmaps made. YES when done.
- (BOOL)drawTurnPieces:(ADIFMapTurnPicture *)p turn:(ADIFMapTurn *)t until:(double)deadline piece:(double)piece {
    if (p.made) return YES;
    // The parts' own intervals (layer.map among them) not told to the timing hook: they are this picture's, not a frame's.
    mapview::TimingHook hook = mapview::timingHook;
    mapview::timingHook = nullptr;
    auto done = [&] { return p.prepared && p->tiles.empty(); };
    do {
        double t0 = nowSeconds();
        if (!p.prepared) {
            __block BOOL kept = NO;
            [self inTurnPicture:p turn:t draw:^{ kept = [self keepShapesUntil:std::min(deadline, t0 + piece)]; }];
            p.prepared = kept;
        } else {
            auto [left, top, tw, th] = p->tiles.back();
            auto items = [&](int x, int y, int w, int h) {
                NSRect area;
                mapview::ViewTransform xf = [self turnTile:p left:x top:y width:w height:h area:&area];
                __block size_t n = 0;
                [self inTurnPicture:p turn:t draw:^{ n = [self turnedItemsIn:area transform:xf]; }];
                return n;
            };
            // Split while it has more texels than the pieces drew in kPieceTime, or meets too many shapes (each drawn whole, but cut
            // to the tile: cutPieces, so a quarter of a large one draws only what of it reaches the quarter).
            bool split = std::max(tw, th) > kLeastTile && ((double)tw * th > p->texelsPerPiece || items(left, top, tw, th) > kItemsPerPiece);
            if (split) {
                p->tiles.pop_back();  // in four, the top left last: drawn first
                int w1 = (tw + 1) / 2, h1 = (th + 1) / 2;
                for (auto [x, y, w, h] : std::initializer_list<std::array<int, 4>>{
                         {left + w1, top + h1, tw - w1, th - h1}, {left, top + h1, w1, th - h1}, {left + w1, top, tw - w1, h1}, {left, top, w1, h1}})
                    if (w > 0 && h > 0) p->tiles.push_back({x, y, w, h});
                continue;
            }
            p->tiles.pop_back();
            [self drawTurnTile:p turn:t left:left top:top width:tw height:th];
            double took = nowSeconds() - t0;  // the next tiles no larger than the pieces drew in kPieceTime
            if (took > kPieceTime) p->texelsPerPiece = std::max((double)kLeastTile * kLeastTile, (double)tw * th * kPieceTime / took);
            else if (took < kPieceTime / 3) p->texelsPerPiece = std::min(p->mostPerPiece, p->texelsPerPiece * 2);
            // What the next picture of its kind begins at: the fewest texels a piece lately would draw in kPieceTime, from pieces of
            // kFirstPiece texels or more (a smaller one's time is mostly what any piece costs, the parts' own, not its texels').
            double &lately = t->texelsLately[p.region ? 0 : 1], fit = (double)tw * th * kPieceTime / std::max(took, 1e-6);
            if ((double)tw * th >= kFirstPiece)
                lately = std::clamp(lately > 0 ? std::min(lately, fit) : fit, (double)kLeastTile * kLeastTile, (double)kTile * kTile);
        }
        double took = (nowSeconds() - t0) * 1000;
        gTileTimes.push_back(took);
        p.cost = p.cost + took;
    } while (!done() && nowSeconds() < deadline);
    mapview::timingHook = hook;
    if (!done()) return NO;
    TurnGpu &g = gpu();
    id<MTLCommandBuffer> cb = [g.queue commandBuffer];  // the mipmaps, on the GPU, before the first step's drawing (one queue)
    id<MTLBlitCommandEncoder> blit = [cb blitCommandEncoder];
    [blit generateMipmapsForTexture:p.texture];
    [blit endEncoding];
    [cb commit];
    if (p.region) t->regionCost = p.cost;
    p.made = YES;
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
        if (t) t.world = t.region = t.drawing = nil, t->relief.reset(), t->regionCaches.reset();
        _turnCaches.reset();
        return;
    }
    // Not while the Map is closed (its own window ordered out): what was let go then stays so until it shows (letGoOfTurn).
    if (self.gesturing || !self.window.visible || self.isHiddenOrHasHiddenAncestor || NSIsEmptyRect(self.bounds)) return;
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

// A slice of the picture being drawn, then the next: while the Map is still the one prepareGestureParts began, during a gesture on the
// globe the region's made ahead (keepTurnAhead). None when what it is drawn for changed (begun again a moment after the Map is next
// still, or at the gesture's next step).
- (void)makeTurnSlice {
    ADIFMapTurn *t = (ADIFMapTurn *)_turn;
    if (!t || !self.window.visible || self.isHiddenOrHasHiddenAncestor || ![self globe]) return;
    BOOL during = self.gesturing;
    ADIFMapTurnPicture *p = during ? t.ahead : t.drawing;
    if (!p || p.made) return;
    BOOL same = p.generation == _turnGeneration && p.palette == _look.palette && p.scale == [self turnScale] && p.sky == [self skyNow] &&
                [p.space isEqualToString:[self turnSpaceName]] &&
                (during ? NSEqualSizes(p.viewSize, self.bounds.size) : !p.region || [self regionSuitsView:p]);
    if (!same) {
        if (during) return (void)(t.ahead = nil, ++gAheadDropped);
        t.drawing = nil;
        return [self gestureWillComeLater];
    }
    double start = nowSeconds();
    double budget = during ? kGestureSlice : kSliceBudget;
    BOOL done = [self drawTurnPieces:p turn:t until:start + budget piece:budget];
    gSliceTimes.push_back((nowSeconds() - start) * 1000);
    if (gAfterSlice) gAfterSlice();
    if (!done) return [self turnSliceLater];
    if (during) return [self takeTurnAhead];  // the turn goes on from it once it suits the view better (takeTurnAhead)
    if (p.region) t.region = p;
    else t.world = p;
    t.drawing = nil;
    [self performSelector:@selector(prepareGestureParts) withObject:nil afterDelay:0 inModes:@[ NSDefaultRunLoopMode ]];  // the next one
}

#pragma mark - Kept ahead during a gesture

// How far the globe's middle can turn (degrees of arc) from where the region's picture was drawn before the turn can't show it: some
// 10 degrees while the region holds the whole disc (its inner circle seen past kLeastTexels foreshortened, kInner), less zoomed in,
// where its margin (kRegionMargin points round the view) runs out first. Short of what turnCovers allows, for the steps between.
- (double)turnReach {
    double perDegree = [self ppu];  // points a degree of arc at the disc's middle
    return std::min(10.0, 0.8 * kRegionMargin / std::max(perDegree, 1e-9));
}

- (void)turnStepTaken {
    ADIFMapTurn *t = (ADIFMapTurn *)_turn;
    if (!t || !_gesture.globe) return;
    if (t->hasLast) t->prevLat = t->lastLat, t->prevLon = t->lastLon, t->prevAt = t->lastAt, t->prevPpu = t->lastPpu, t->hasPrev = true;
    t->lastLat = _pr.centerLat(), t->lastLon = _pr.centerLon(), t->lastAt = nowSeconds(), t->lastPpu = [self ppu], t->hasLast = true;
    // Paused once no step has come for twice the time between the last two (a key's repeats keep their own pace), kTurnPause at least.
    double pause = t->hasPrev ? std::clamp(2 * (t->lastAt - t->prevAt), kTurnPause, 0.5) : kTurnPause;
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(turnPaused) object:nil];
    [self performSelector:@selector(turnPaused) withObject:nil afterDelay:pause inModes:@[ NSDefaultRunLoopMode ]];
    [self keepTurnAhead:YES];
}

- (void)turnPaused {
    if (self.gesturing && _gesture.globe) [self keepTurnAhead:NO];
}

// The region's picture made again during a gesture on the globe, where the turn is heading: from the last two steps, as far on as the
// last region took to make (its pieces' time, the steps between taking some of the run loop), or, paused (`moving` NO), round the
// view's middle; none while the region drawn is near enough. One under way is kept while the view is still coming to it.
- (void)keepTurnAhead:(BOOL)moving {
    ADIF_ASSERT_MAIN("the globe's turn kept ahead");
    ADIFMapTurn *t = (ADIFMapTurn *)_turn;
    if (!t || !gpu().device || !self.window || ![self globe] || !t->hasLast) return;
    double reach = [self turnReach], lat = t->lastLat, lon = t->lastLon, ppu = [self ppu];
    if (moving && t->hasPrev && t->lastPpu != t->prevPpu) return;  // zooming: made for the zoom it pauses at
    double toLat = lat, toLon = lon;
    if (double dt = t->lastAt - t->prevAt; moving && t->hasPrev && dt > 0 && dt < 0.5) {
        // The step at which it will be made (its pieces take some of the run loop between the steps, the steps the rest), and as many
        // past it as it covers each way; the steps' own turn carried on in latitude and longitude, as the arrow keys and a drag turn it.
        double step = arcBetween(t->prevLat, t->prevLon, lat, lon), make = std::max(t->regionCost, 1.0) / 1000 * 1.5;
        double steps = std::max(1.0, std::ceil(make / dt)) + (step > 0 ? std::floor(reach / step) : 0);
        if (step > 0) steps = std::min(steps, std::max(1.0, 6 * reach / step));  // not past the far side's reach
        double dLon = std::remainder(lon - t->prevLon, 360.0), dLat = lat - t->prevLat;
        toLat = std::clamp(lat + dLat * steps, -89.0, 89.0), toLon = std::remainder(lon + dLon * steps, 360.0);
    }
    auto suits = [&](ADIFMapTurnPicture *r) {
        return r.texture && r.ppu == ppu && NSEqualSizes(r.viewSize, self.bounds.size) && [self turnPicture:r showsLookWithLog:NO];
    };
    if (suits(t.region) && arcBetween(t.region.lat, t.region.lon, toLat, toLon) <= reach / 2) return;
    if (ADIFMapTurnPicture *a = t.ahead) {
        double now = arcBetween(a.lat, a.lon, lat, lon), before = t->hasPrev ? arcBetween(a.lat, a.lon, t->prevLat, t->prevLon) : now;
        if (a.ppu == ppu && (now <= reach || (moving && now < before))) return a.made ? (void)0 : [self turnSliceLater];
        t.ahead = nil, ++gAheadDropped;  // the view went past it, or away
    }
    if (t.drawing.region) t.drawing = nil;  // a region left off for the gesture: for where it began
    if ((t.ahead = [self beginTurnPicture:YES lat:toLat lon:toLon])) ++gAheadBegun, [self turnSliceLater];
}

// The region made ahead taken for the turn once it is made and covers the view where the region shown doesn't (turnCovers; called at
// each step on the globe before its pictures are asked whether they cover it, and when it is made). The one it replaces is kept, made,
// in its place: a gesture that turns back takes it again when it covers the view once more (or lets it go once it has gone away from
// it, keepTurnAhead).
- (void)takeTurnAhead {
    ADIFMapTurn *t = (ADIFMapTurn *)_turn;
    ADIFMapTurnPicture *a = t.ahead, *r = t.region;
    if (!a.made) return;
    BOOL shown = r.texture && r.ppu == a.ppu && NSEqualSizes(r.viewSize, a.viewSize) && [self turnPicture:r showsLookWithLog:NO];
    if (shown && [self turnCovers]) return;
    t.region = a;
    if (shown && ![self turnCovers]) return (void)(t.region = r);  // neither covers it: the one shown kept
    t.ahead = shown ? r : nil, ++gAheadMade;
}

- (void)turnGestureEnded {
    ADIFMapTurn *t = (ADIFMapTurn *)_turn;
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(turnPaused) object:nil];
    if (!t) return;
    if (t.ahead) t.ahead = nil, ++gAheadDropped;
    t->aheadCaches.reset(), t->aheadRelief.reset();
    t->hasLast = t->hasPrev = false;
}

- (void)letGoOfTurn {
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(makeTurnSlice) object:nil];
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(prepareGestureParts) object:nil];
    _turnCaches.reset();
    ADIFMapTurn *t = (ADIFMapTurn *)_turn;
    if (!t) return;
    t.world = t.region = t.drawing = t.ahead = nil;
    t->relief.reset(), t->regionCaches.reset(), t->aheadCaches.reset(), t->aheadRelief.reset();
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
    NSString *drawing = t.drawing ? [NSString stringWithFormat:@"%@ %@ %@", t.drawing.region ? @"region" : @"world", size(t.drawing),
                                                               t.drawing.prepared ? @"tiles" : @"shapes"]
                                  : @"none";
    return [NSString stringWithFormat:@"shown %d, picture %@, region %@, drawing %@, last frame: turned to %.6f %.6f, radius %.4f, centre "
                                      @"%.4f %.4f, region %d; covers %d (last short: %@); gpu %.3f ms; ahead: made %zu, begun %zu, "
                                      @"given up %zu, drawing %@",
                                      !t.metal.hidden, size(t.world), size(t.region), drawing, t.shownLat, t.shownLon, t.shownRadius,
                                      t.shownCentre.x, t.shownCentre.y, t.shownRegion, [self turnCovers], gShort, gGpuMs.load(), gAheadMade,
                                      gAheadBegun, gAheadDropped, t.ahead ? @"yes" : @"no"];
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
        while (ADIFMapTurnPicture *p = t.drawing)
            if ([self drawTurnPieces:p turn:t until:0 piece:kSliceBudget]) {
                if (p.region) t.region = p;
                else t.world = p;
                t.drawing = nil;
            }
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

// The pieces' and the slices' times (ms) since this was last asked: how many, the median, the longest and the pieces' sum.
- (NSString *)turnTilesForTests {
    std::vector<double> v = gTileTimes, w = gSliceTimes;
    gTileTimes.clear(), gSliceTimes.clear();
    std::sort(v.begin(), v.end()), std::sort(w.begin(), w.end());
    return [NSString stringWithFormat:@"pieces %zu: median %.1f, longest %.1f, sum %.1f; slices %zu: median %.1f, longest %.1f", v.size(),
                                      v.empty() ? 0.0 : v[v.size() / 2], v.empty() ? 0.0 : v.back(), std::accumulate(v.begin(), v.end(), 0.0),
                                      w.size(), w.empty() ? 0.0 : w[w.size() / 2], w.empty() ? 0.0 : w.back()];
}

// The texel each picture holds at a place (its first level, as the tiles wrote it): the region's by its own projection and area, as
// texelsAt: works it out; the world's by longitude and latitude. Bytes in the texture's order (BGRA), said as A R G B.
- (NSString *)turnTexelsForTests:(double)lon lat:(double)lat {
    ADIFMapTurn *t = (ADIFMapTurn *)_turn;
    auto texel = [](ADIFMapTurnPicture *p, double u, double v) -> NSString * {
        if (!p.texture || !p.made || !(u >= 0 && v >= 0 && u < p.texture.width && v < p.texture.height)) return @"none";
        uint8_t px[4] = {0, 0, 0, 0};
        [p.texture getBytes:px bytesPerRow:4 fromRegion:MTLRegionMake2D((NSUInteger)u, (NSUInteger)v, 1, 1) mipmapLevel:0];
        return [NSString stringWithFormat:@"%u %u %u %u", px[3], px[2], px[1], px[0]];
    };
    NSString *region = @"none", *world = @"none";
    if (ADIFMapTurnPicture *r = t.region; r.texture) {
        adif::Projector turned(adif::Projection::Globe, r.lat, r.lon);
        double x, y;
        if (turned.forward(lon, lat, &x, &y)) {
            NSPoint mid = NSMakePoint(r.viewSize.width / 2 - NSMinX(r.area), r.viewSize.height / 2 - NSMinY(r.area));
            region = texel(r, (mid.x + x * r.ppu) * r.density, (double)r.texture.height - (mid.y + y * r.ppu) * r.density);
        }
    }
    if (ADIFMapTurnPicture *w = t.world; w.texture)
        world = texel(w, (lon + 180) / 360 * (double)w.texture.width, (90 - lat) / 180 * (double)w.texture.height);
    return [NSString stringWithFormat:@"region %@, world %@", region, world];
}

// The region being made ahead during a gesture, finished now, every piece at once (the harness's: as if the run loop had the time
// between two steps). NO when none is under way.
- (BOOL)finishTurnAheadForTests {
    ADIFMapTurn *t = (ADIFMapTurn *)_turn;
    ADIFMapTurnPicture *p = t.ahead;
    if (!p || !self.gesturing) return NO;
    while (![self drawTurnPieces:p turn:t until:0 piece:kGestureSlice]) {
    }
    [self takeTurnAhead];
    return YES;
}

// A block run after each slice of the making (nil: none). For the harness's check that the run loop goes on between slices.
- (void)setTurnSliceHookForTests:(void (^)(void))hook {
    gAfterSlice = [hook copy];
}

@end
