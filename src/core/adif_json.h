// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// A small JSON reader (RFC 8259) for the core: the Interactive Map's outline sources (Overpass answers, GeoJSON, ArcGIS
// query results), the online services' answers, the integration catalog and accounts file, and what the settings keep as
// JSON. Numbers are doubles, strings UTF-8 (\u escapes and surrogate pairs decoded), object members kept in order. Bounded
// against hostile or broken input: at most 64 levels deep and `maxValues` values in all.
//
// Coordinates come in their hundreds of thousands, so arrays are packed where they can be: an array of numbers, of
// equal-length arrays of two or three numbers ([[lon, lat], …]), or of objects with just "lat" and "lon" (Overpass's
// geometry) keeps its numbers in one flat vector (`packed`, `stride` numbers an element; lat and lon objects become
// (lon, lat) pairs).
#pragma once

#include <cstddef>
#include <cstdint>
#include <string>
#include <string_view>
#include <utility>
#include <vector>

namespace adif::json {

/// A JSON value, read.
struct Value {
    /// What kind of value it is.
    enum class Type : uint8_t { Null, Bool, Number, String, Array, Object };
    Type type = Type::Null;                              ///< Its kind.
    bool boolean = false;                                ///< Bool.
    double number = 0;                                   ///< Number.
    std::string text;                                    ///< String.
    std::vector<Value> items;                            ///< Array, unless packed.
    std::vector<double> packed;                          ///< Array, packed: stride numbers an element.
    uint8_t stride = 0;  ///< 0 items; 1 numbers; 2 or 3 number arrays (or lat and lon objects: 2).
    std::vector<std::pair<std::string, Value>> members;  ///< Object, in order.

    /// It is an array.
    bool isArray() const { return type == Type::Array; }
    /// It is an object.
    bool isObject() const { return type == Type::Object; }
    /// It is a string.
    bool isString() const { return type == Type::String; }
    /// It is a number.
    bool isNumber() const { return type == Type::Number; }
    /// An array's length, packed or not; 0 for anything else.
    size_t size() const { return type != Type::Array ? 0 : stride ? packed.size() / stride : items.size(); }
    /// An object's member (the first of that name), or nullptr.
    const Value *get(std::string_view key) const;
    /// The member's text, or "" when it is missing or not a string.
    std::string str(std::string_view key) const;
};

/// Reads one JSON value, a UTF-8 byte order mark skipped; false, with why, when the text isn't one value or breaks a bound
/// (64 levels, `maxValues` values in all).
bool parse(std::string_view text, Value *out, std::string *why, size_t maxValues = 50'000'000);

}  // namespace adif::json
