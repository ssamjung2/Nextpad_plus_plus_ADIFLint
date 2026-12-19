// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The Interactive Map's 1:10m detail for zooming in: land, lakes, rivers, borders, state and province lines, urban areas
// and 7,300 cities, from Natural Earth (public domain), in data/map-detail.bin beside the plugin. Read once; each shape
// keeps its box, so a zoomed-in map draws only the shapes in view.
//
// See:       tools/gen_map_detail.py, which writes the file and describes its format.
#pragma once

#include <array>
#include <cstddef>
#include <string>
#include <string_view>
#include <utility>
#include <vector>

namespace adif {

/// A layer of the detail file, in the file's order of kinds (0 land to 5 urban areas).
enum class DetailLayer { Land, Lakes, Rivers, Borders, States, Urban };
/// How many layers there are (DetailLayer's values).
constexpr size_t kDetailLayers = 6;

/// A shape of a layer: its box and where its points are.
struct DetailShape {
    float west = 0, south = 0, east = 0, north = 0;  ///< Its box, in degrees, rounded outward.
    int rank = 0;                                    ///< Rivers: Natural Earth's scalerank; states: min zoom x 10; else 0.
    size_t first = 0, count = 0;                     ///< Its points in the layer: the first's index and how many.
};

/// A city the map may label.
struct DetailCity {
    std::string name;  ///< UTF-8.
    double lat = 0, lon = 0;
    long population = 0;
    double minZoom = 0;  ///< Natural Earth's: the web-map zoom from which it is worth showing.
};

/// The detail file, read: each layer's shapes and points, and the cities.
class MapDetail {
public:
    /// Reads the file's bytes; false (with the reason, translated) when they are not a whole detail file, leaving it empty.
    bool load(std::string_view bytes, std::string *error = nullptr);
    /// True until a file with cities has been read.
    bool empty() const { return cities_.empty(); }
    /// A layer's shapes, in the file's order.
    const std::vector<DetailShape> &shapes(DetailLayer l) const { return shapes_[(size_t)l]; }
    /// A shape's points (lon, lat); none when they aren't in this layer.
    std::vector<std::pair<double, double>> points(DetailLayer l, const DetailShape &s) const;
    /// The indexes of a layer's shapes whose box meets this box of longitude and latitude.
    std::vector<size_t> within(DetailLayer l, double west, double south, double east, double north) const;
    /// The cities, most populous first.
    const std::vector<DetailCity> &cities() const { return cities_; }

private:
    std::array<std::vector<DetailShape>, kDetailLayers> shapes_;
    std::array<std::vector<float>, kDetailLayers> pts_;  // lon, lat, lon, lat...
    std::vector<DetailCity> cities_;
};

}  // namespace adif
