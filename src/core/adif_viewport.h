// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The map's view, and the least move that brings a place into it at the zoom it has: what the Interactive Map does when the contact
// being logged turns out to be outside it.
//
// A flat map slides, as far as a drag could take it (it stops at the world's edge); the globe turns the short way round toward the
// place, north kept up. Neither goes further than it must, and neither changes the scale.
#pragma once

#include "adif_projection.h"

#include <vector>

namespace adif {

/// A part of the view, in points from its bottom left corner.
struct ViewRect {
    double left = 0, bottom = 0, right = 0, top = 0;  ///< its edges, in points
};

/// What the view shows: the projection (the globe's as it is turned), the plane point in its middle, its scale and its size.
struct Viewport {
    Projector pr;                     ///< The projection, the globe's turned to its middle.
    double cx = 0, cy = 0;            ///< The plane point in the middle (0, 0 on the globe, always centred).
    double scale = 1;                 ///< Points to a unit of the plane.
    double width = 0, height = 0;     ///< In points.
    std::vector<ViewRect> covered;    ///< The parts something else covers: the legend, the zoom bar.
};

/// Where a place is in the view, in points from its bottom left corner; false when it has no place there (behind the globe).
bool placeInView(const Viewport &v, double lat, double lon, double *x, double *y);

/// Whether a mark of `radius` points about the place is wholly in the view, with nothing covering any of it.
bool inView(const Viewport &v, double lat, double lon, double radius);

/// The view moved no further than brings a mark of `radius` points about the place in, at least `margin` points from the view's edges
/// and clear of what covers it; as it is when the mark is in view already. Where the world's edge, or too small a view, leaves no such
/// place, as near to one as it can come.
Viewport broughtIn(const Viewport &v, double lat, double lon, double radius, double margin);

}  // namespace adif
