// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// PMTiles version 3, the files of Map Detail's regions: one file of map tiles that is read by byte ranges
// (github.com/protomaps/PMTiles, spec/v3/spec.md, and go-pmtiles' directory.go, tile_id.go and extract.go, read 2026-10-18).
// The Map keeps OpenStreetMap detail for the regions the user downloads in such files, cut from Protomaps' daily planet build
// the way `pmtiles extract` does it: the header and root directory, then the leaf directories the region needs, then its
// tiles' bytes.
//
// All integers are little-endian. A directory is a varint count, then the tile-id deltas, the run lengths, the lengths and the
// offsets (offset + 1, or 0 for "right after the previous entry"), compressed with the archive's internal compression. A run
// length of 0 marks a leaf directory, its offset counted from the leaf directories' start.
#pragma once

#include <array>
#include <cstddef>
#include <cstdint>
#include <map>
#include <string>
#include <string_view>
#include <utility>
#include <vector>

namespace adif::pmtiles {

/// How an archive compresses its directories, metadata or tiles, as the header stores it.
enum Compression : uint8_t { kCompressionUnknown = 0, kNone = 1, kGzip = 2, kBrotli = 3, kZstd = 4 };
/// What the tiles are, as the header stores it.
enum TileType : uint8_t { kTypeUnknown = 0, kMvt = 1, kPng = 2, kJpeg = 3, kWebp = 4, kAvif = 5, kMlt = 6 };

/// The header's size.
constexpr size_t kHeaderBytes = 127;
/// The bytes at the start of an archive that hold the header and the root directory.
constexpr size_t kFirstBytes = 16384;
/// The highest zoom a tile id can have here.
constexpr int kMaxZoom = 31;

/// An archive's header: where its sections are, what its tiles are, and the area and zooms they cover.
struct Header {
    uint64_t rootOffset = 0, rootLength = 0;          ///< The root directory, from the file's start.
    uint64_t metadataOffset = 0, metadataLength = 0;  ///< The metadata (JSON), compressed as the directories are.
    uint64_t leafOffset = 0, leafLength = 0;          ///< The leaf directories.
    uint64_t dataOffset = 0, dataLength = 0;          ///< The tiles' bytes.
    uint64_t addressedTiles = 0, tileEntries = 0, tileContents = 0;  ///< 0: unknown.
    bool clustered = false;  ///< The tiles' bytes are in tile id order, so a region's can be read in a few ranges.
    uint8_t internalCompression = kCompressionUnknown, tileCompression = kCompressionUnknown, tileType = kTypeUnknown;
    uint8_t minZoom = 0, maxZoom = 0;
    int32_t minLonE7 = 0, minLatE7 = 0, maxLonE7 = 0, maxLatE7 = 0;  ///< Degrees × 10,000,000.
    uint8_t centerZoom = 0;
    int32_t centerLonE7 = 0, centerLatE7 = 0;  ///< Degrees × 10,000,000.
};
/// The header from the first 127 bytes (or more) of an archive; false, with why, when they are not one.
bool parseHeader(std::string_view bytes, Header *h, std::string *why);
/// A header as its 127 bytes.
std::string headerBytes(const Header &h);

/// One entry of a directory: a run of tiles that share bytes, or a leaf directory.
struct Entry {
    uint64_t tileId = 0;
    uint64_t offset = 0;     ///< A tile: from the tile data's start; a leaf: from the leaf directories' start.
    uint32_t length = 0;
    uint32_t runLength = 0;  ///< Tiles tileId .. tileId + runLength - 1 share these bytes; 0: a leaf directory.
};
/// A directory, already decompressed. At most maxEntries; false, with why, when malformed.
bool parseDirectory(std::string_view raw, std::vector<Entry> *out, std::string *why, size_t maxEntries = 10'000'000);
/// A directory as its bytes, not compressed.
std::string directoryBytes(const std::vector<Entry> &entries);
/// The entry that holds a tile id in a directory sorted by tile id: a tile run containing it, or the leaf directory to look
/// in; nullptr when neither.
const Entry *findEntry(const std::vector<Entry> &dir, uint64_t id);

/// A tile's id: zoom by zoom, each zoom's tiles along a Hilbert curve, after all the tiles of the zooms below
/// ((4^z - 1) / 3 of them). 0/0/0 is 0, 1/0/0 is 1, 12/3423/1763 is 19078479. 0 for a tile out of range.
uint64_t tileId(int z, uint32_t x, uint32_t y);
/// A tile's zoom, x and y from its id; false when the id is past the highest zoom.
bool tileZxy(uint64_t id, int *z, uint32_t *x, uint32_t *y);

/// Inflates gzip (zlib) data, refusing it when it inflates to more than `limit` bytes.
bool gunzip(std::string_view in, std::string *out, size_t limit, std::string *why);
/// Deflates data as gzip; "" when zlib won't start.
std::string gzip(std::string_view in);
/// Decompresses by the archive's compression: none or gzip (others are refused), at most `limit` bytes.
bool decompress(uint8_t compression, std::string_view in, std::string *out, size_t limit, std::string *why);

/// A longitude's x on Web Mercator tiles of zoom z (the ones PMTiles and OpenStreetMap use): from the west at 180° W.
double tileX(double lon, int z);
/// A latitude's y on Web Mercator tiles of zoom z: from the north at 85.0511° N (clamped there).
double tileY(double lat, int z);
/// The longitude at x on tiles of zoom z.
double tileLon(double x, int z);
/// The latitude at y on tiles of zoom z.
double tileLat(double y, int z);

/// The tile ids, from minZoom to maxZoom, of the tiles an area touches: rings of (lon, lat), a point inside an odd number of
/// them being inside (as the Map's overlays). Sorted, each once; empty when maxZoom is above 20 or the zooms are out of order.
std::vector<uint64_t> coveringTiles(const std::vector<std::vector<std::pair<double, double>>> &rings, int minZoom, int maxZoom);

/// A range of an archive's bytes: from `offset`, `length` of them.
struct Range {
    uint64_t offset = 0, length = 0;
};
/// Cutting a region out of a big archive read by ranges, as go-pmtiles' extract does, in steps a caller drives (each fetch may
/// happen anywhere, in any order):
///   1. start() with the archive's first 16 KB;
///   2. while directoryRanges() isn't empty, fetch each and give it to addDirectories(); metadataRange() as well, to
///      metadata();
///   3. then tileCount() and tileBytes() say what the tiles will take, and dataRanges() are the ranges of the archive to fetch
///      (nearby tiles merged into one, with a little more read);
///   4. head() is the new archive up to its tile data; then, in dataRanges() order, the bytes copyFrom(i, fetched) gives for
///      each range follow it.
class Extract {
public:
    /// tiles: sorted, as coveringTiles gives them. bounds: west, south, east, north for the new header.
    Extract(std::vector<uint64_t> tiles, std::array<double, 4> bounds);
    /// Reads the header and root directory from the archive's first bytes; false, with why, when they aren't there or the
    /// archive can't be cut by ranges (not clustered, or its directories neither gzip nor uncompressed).
    bool start(std::string_view first, std::string *why);
    /// The source archive's header.
    const Header &source() const { return src_; }
    /// What is still to fetch: leaf directories, those next to each other in one range of up to 8 MB.
    std::vector<Range> directoryRanges() const;
    /// Takes a fetched directory range; false, with why, when it is the wrong length or a directory in it is damaged.
    bool addDirectories(const Range &r, std::string_view bytes, std::string *why);
    /// Where the source's metadata is.
    Range metadataRange() const { return {src_.metadataOffset, src_.metadataLength}; }
    /// Takes the fetched metadata, as the source compressed it; false, with why, when it is the wrong length or damaged.
    bool metadata(std::string_view compressed, std::string *why);
    /// Every directory and the metadata are in, and the tiles are known.
    bool planned() const { return planned_; }
    /// The tiles the archive has, of those asked for.
    size_t tileCount() const { return tiles_.size(); }
    /// Their bytes, each shared tile once.
    uint64_t tileBytes() const { return tileBytes_; }
    /// The ranges of the source to fetch for the tiles: across the smallest gaps first until the extra bytes read reach
    /// `overfetch` × the tiles' bytes, each under 16 MB.
    std::vector<Range> dataRanges(double overfetch = 0.05) const;
    /// The new archive up to its tile data: header, root directory, metadata and leaf directories.
    std::string head();
    /// The part of a fetched data range that goes into the new archive; "" when the index or the length is wrong.
    std::string copyFrom(size_t rangeIndex, std::string_view fetched) const;

private:
    bool plan(std::string *why);
    void findLeaves();
    std::vector<uint64_t> wanted_;
    std::array<double, 4> bounds_;
    Header src_;
    std::vector<Entry> root_;
    std::map<uint64_t, std::vector<Entry>> leaves_;  // by absolute offset in the archive
    std::vector<Range> pendingLeaves_;
    std::string metadata_;  // as the source compressed it
    bool haveMetadata_ = false, planned_ = false;
    struct Tile {
        uint64_t id, srcOffset;  // absolute
        uint32_t length;
    };
    std::vector<Tile> tiles_;
    struct Content {
        uint64_t srcOffset;
        uint32_t length;
    };
    std::vector<Content> contents_;  // each shared tile once, by source offset
    uint64_t tileBytes_ = 0;
    mutable std::vector<Range> ranges_;
    mutable std::vector<std::pair<size_t, size_t>> rangeContents_;  // per range: contents_[first, last)
    mutable double rangesOverfetch_ = -1;
};

/// A tile archive on disk, for drawing: the header, the root directory, and the leaves read as needed (the last 64 kept).
/// Tiles come back decompressed. One thread at a time: its leaf cache isn't locked.
class Archive {
public:
    /// Opens an archive and reads its header and root directory; false, with why, when it can't.
    bool open(const std::string &path, std::string *why);
    /// The open archive's header.
    const Header &header() const { return h_; }
    /// A tile's bytes (an MVT, decompressed), or false (none there, or the file is damaged).
    bool tile(int z, uint32_t x, uint32_t y, std::string *out);
    /// Closes the file.
    ~Archive();

private:
    bool read(uint64_t offset, uint64_t length, std::string *out);
    bool directory(uint64_t offset, uint64_t length, std::vector<Entry> *out);
    int fd_ = -1;
    Header h_;
    std::vector<Entry> root_;
    std::vector<std::pair<uint64_t, std::vector<Entry>>> leafCache_;  // most recent last
};

}  // namespace adif::pmtiles
