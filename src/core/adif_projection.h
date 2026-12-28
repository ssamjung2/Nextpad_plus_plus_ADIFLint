// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The Interactive Map's projections, and the great circles and arches drawn on them. Plane units are degree-sized (a unit
// is a degree of longitude at the equator, or of arc from the centre on the globe), so zoom and labels behave alike in all
// of them.
//
// See: each projection's source beside it (Projection); the tests check the globe's bearings against initialBearing
//      (adif_geo.h).
#pragma once

#include <utility>
#include <vector>

namespace adif {

/// A map projection.
enum class Projection {
    /// Equirectangular (plate carrée): x = longitude, y = latitude.
    Equirectangular,
    /// Mercator: y = ln(tan(pi/4 + lat/2)), cut at 85.05 degrees (where the map is square).
    Mercator,
    /// Equal Earth, equal-area, the continents in their true sizes: Šavrič, Patterson and Jenny (2018), "The Equal Earth
    /// map projection", International Journal of Geographical Information Science 33(3); constants and the Newton inverse
    /// as in d3-geo src/projection/equalEarth.js (commit 44b6d89, read 2026-10-10).
    EqualEarth,
    /// The globe: the orthographic projection, the Earth as seen from far away, centred on a point (the oblique aspect,
    /// Snyder 1987, USGS Professional Paper 1395; as d3-geo's orthographic.js with clipAngle 90, read 2026-10-10). Only
    /// the near hemisphere shows, in a disc of radius 57.3 (a unit is a degree of arc at the centre); bearings from the
    /// centre are true.
    Globe
};

/// A projection with its centre (which only the globe uses): longitude and latitude to the plane and back.
class Projector {
public:
    /// The centre's latitude is clamped to ±90 and its longitude brought into -180...180.
    explicit Projector(Projection p = Projection::Equirectangular, double centerLat = 0, double centerLon = 0);
    /// The projection.
    Projection kind() const { return kind_; }
    /// The centre's latitude, in degrees.
    double centerLat() const { return lat0_; }
    /// The centre's longitude, in degrees (-180...180).
    double centerLon() const { return lon0_; }
    /// (lon, lat) in degrees to the plane; false for a point with no place (the far side of the globe). Mercator clamps
    /// latitude to its limit instead.
    bool forward(double lon, double lat, double *x, double *y) const;
    /// Whether the point is on the globe's near side; always true for the flat maps.
    bool visible(double lon, double lat) const;
    /// The plane to (lon, lat); false outside the world.
    bool inverse(double x, double y, double *lon, double *lat) const;
    /// The world's extent on the plane.
    void bounds(double *minX, double *minY, double *maxX, double *maxY) const;
    /// The world's edge as plane points (closed), for the ocean and for clipping.
    std::vector<std::pair<double, double>> outline() const;

private:
    Projection kind_;
    double lat0_, lon0_;
};

/// A piece of a shape on the plane: its points, and whether it is a closed polygon.
struct ShapePiece {
    std::vector<std::pair<double, double>> pts;
    bool closed = false;
};
/// A shape's points (lon, lat) as pieces on the plane. On the globe, a polygon that passes behind follows the rim there
/// (from where it crosses the horizon to where it comes back), one wholly behind is dropped, and a line is cut into the
/// pieces in front, each ending on the rim. On the flat maps a polygon is one closed piece, and a line that `wraps` (a
/// path or ring that may cross the 180th meridian) is cut where it does.
std::vector<ShapePiece> projectShape(const Projector &pr, const std::vector<std::pair<double, double>> &pts, bool polygon, bool wraps);

/// Points (lon, lat) along the short great circle from point 1 to point 2, about every `stepDeg` degrees of arc, both ends
/// included. The two ends alone for one point, or for antipodes (which have no single short path).
std::vector<std::pair<double, double>> greatCirclePath(double lat1, double lon1, double lat2, double lon2, double stepDeg = 2);
/// The point `km` from (lat, lon) on the initial bearing `bearingDeg` (a sphere of 6371 km).
void destinationPoint(double lat, double lon, double bearingDeg, double km, double *lat2, double *lon2);

/// A point in space, in Earth radii from the Earth's centre: x toward 0 N 0 E, y toward 0 N 90 E, z toward the north pole.
struct SpacePoint {
    double x, y, z;
};
/// A line arched over the globe from point 1 to point 2. It follows the great circle, rises to `rise` Earth radii above
/// the surface half-way, and leans `leanDeg` to the left of travel (its plane tilts about the chord). The lean is what
/// makes it an arch from above its start: seen from there a great circle, lifted or not, is a straight line.
std::vector<SpacePoint> archedPath(double lat1, double lon1, double lat2, double lon2, double rise, double leanDeg, double stepDeg = 2);
/// Where a satellite at `p` is drawn: over the same place, its height kHeightsDrawn times its own, the same for every satellite, so that
/// their heights keep their proportions. To scale, most amateur satellites would lie on the ground: the ISS, 0.066 Earth radii up, goes
/// to 0.2, one at 1,400 km (0.22) to 0.66, QO-100 (5.6) to 16.9. A point on or under the ground stays.
constexpr double kHeightsDrawn = 3;
SpacePoint liftedPoint(const SpacePoint &p);
/// Points in space on the globe's plane (as Projector::forward draws the surface), cut into the pieces that show: a point
/// is hidden when it is on the far side and inside the globe's disc, so an arch can be seen over the horizon. Empty unless
/// `globe` is the Globe.
std::vector<ShapePiece> projectSpace(const Projector &globe, const std::vector<SpacePoint> &pts);
/// One point in space on the globe's plane; false when the globe hides it (its place on the plane is given all the same).
bool projectSpacePoint(const Projector &globe, const SpacePoint &p, double *x, double *y);

/// Everywhere within `radiusDeg` degrees of arc (under 180) of (lat, lon), for a flat map: closed shapes (lon, lat), each inside
/// -180...180, cut at the 180th meridian and closed along a pole the cap covers. On the globe use capCircle with projectShape.
std::vector<std::vector<std::pair<double, double>>> capShapes(double lat, double lon, double radiusDeg);
/// The edge of that cap, all the way round (lon, lat), the first point again at the end.
std::vector<std::pair<double, double>> capCircle(double lat, double lon, double radiusDeg, double stepDeg = 3);

}  // namespace adif
