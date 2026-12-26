// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// Spots: a station heard or worked on a frequency, from POTA, WWFF, Spothole, ClubsOTA, a DX cluster, PSKReporter or
// WSJT-X, in one form for the Spots panel and the Map's Spots layer. Where a spot is on the map, which spots the
// Map's filters keep, a running list that a feed adds to and ages out, and each source's text read and requests built.
//
// Network:  none here: src/plugin's Spots service and the Spots panel send what these build and pass in what arrives.
#pragma once

#include "adif_country.h"
#include "adif_parks.h"
#include "adif_profiles.h"
#include "adif_world.h"

#include <cstddef>
#include <map>
#include <set>
#include <string>
#include <string_view>
#include <vector>

namespace adif {

// MARK: - Spots

/// Where a spot came from.
enum class SpotSource { Pota, Wwff, Spothole, Cluster, PskReporter, Wsjtx, ClubsOTA };
/// A source's name as shown: "POTA", "WWFF", "Spothole", "DX cluster" (marked for translation), "PSKReporter", "WSJT-X",
/// "ClubsOTA".
const char *spotSourceName(SpotSource s);

/// One spot, as every source is read into.
struct Spot {
    SpotSource source = SpotSource::Pota;
    std::string key;           ///< the source's id, else one made of the spot (call, reference, frequency and mode; a cluster's,
                               ///< PSKReporter's or WSJT-X's: its stations, frequency and time), so a refresh keeps a selection
    long long epoch = 0;       ///< when it was spotted, Unix seconds UTC; 0 when the source doesn't say
    std::string time;          ///< HH:MM UTC, as shown
    std::string activator;     ///< the station spotted
    std::string khz, band, mode;  ///< the frequency in kHz as shown ("14074", "7032.5"), its band, and the mode
    std::string program;       ///< POTA, WWFF, GMA...; "" for a plain DX spot
    std::vector<std::string> refs;  ///< every reference of the spot
    std::string reference;     ///< the first, with "+n" for more
    std::string park;          ///< the reference's name
    std::string location;      ///< POTA's location ("US-WI"), the program, Spothole's source, or ClubsOTA's location and source
    std::string spotter;       ///< who spotted it (a cluster or RBN node's "-#" suffix kept)
    std::string spotterGrid;   ///< where the spotter is, when the source says
    std::string grid;          ///< where the spotted station is, when the source says
    std::string comments;      ///< the spotter's comment, as sent
    int snr = 0;               ///< dB, from a skimmer, PSKReporter or WSJT-X; read only when hasSnr
    bool hasSnr = false;       ///< the source gave a signal report
    bool heardMe = false;      ///< PSKReporter: your own signal (you are the activator), heard by the spotter
    /// Turned around for the Map's Who hears: `activator` is a station that heard `spotter` (the station chosen), on its
    /// frequency and mode; the report as it heard it. Shown as "X heard Y", never as "X spotted by Y".
    bool hearer = false;
    /// Where the source says the station and the spotter are (Spothole's dx_ and de_latitude and longitude, ClubsOTA's
    /// park), when it does; `placeExact` when it is better than a country's centre.
    bool placeGiven = false, placeExact = false, spotterPlaceGiven = false;
    /// The places themselves, read only when placeGiven or spotterPlaceGiven says so.
    double lat = 0, lon = 0, spotterLat = 0, spotterLon = 0;
};

// MARK: - Places on the map

/// Where a station is on the map: its grid (the centre of 4, 6 or 8 characters), else the country data's place for its
/// call. A spot's own place (Spot::placeGiven, spotterPlaceGiven) comes first.
struct SpotPlace {
    bool ok = false, exact = false;  ///< found; `exact` for a grid of 6 or more or a spot's exact place
    double lat = 0, lon = 0;
    std::string from;  ///< which: "grid", "country data", "spot"
};
/// A call and grid's place: the grid when it has 4 characters or more (not a placeholder), else the call's country.
SpotPlace stationPlace(std::string_view call, std::string_view grid, const CountryTable *countries);
/// The spotted station's place: the spot's own when it gives a valid one, else stationPlace.
SpotPlace spotPlace(const Spot &s, const CountryTable *countries);
/// The spotter's place: the spot's own when it gives a valid one (never `exact`), else stationPlace of its call.
SpotPlace spotterPlace(const Spot &s, const CountryTable *countries);
/// A spotter's call without a node's suffix, in capitals: "W3LPL-#" and "K1TTT-2" are W3LPL and K1TTT.
std::string spotterCall(std::string_view spotter);

// MARK: - Band activity

/// How a band is doing, from the spots (bandActivity).
struct BandActivity {
    std::string band;                  ///< in lower case
    size_t stations = 0, spotters = 0;  ///< the stations spotted on it and the stations that heard them
    size_t nearSpotters = 0, nearStations = 0;  ///< those spotters within `nearKm` of home, and the stations they heard
    bool nearSnr = false;              ///< a near spotter gave a signal report
    int bestNearSnr = 0;               ///< the best of those reports, dB
    long long newest = 0;              ///< the newest spot's time, Unix seconds
    std::vector<std::pair<std::string, size_t>> continents;  ///< the stations' continents (country data) and counts, the most first
};
/// How each band is doing, in band order. A spotter is near where spotterPlace puts it; without a home (hasHome false),
/// nothing is near. Your own signal (heardMe) is left out.
std::vector<BandActivity> bandActivity(const std::vector<Spot> &spots, bool hasHome, double homeLat, double homeLon, double nearKm,
                                       const CountryTable *countries);

// MARK: - The Map's filters

/// The Map's filters for spots: the Map's own (band, mode and places; dates and confirmed don't apply to spots), plus
/// their age, sources and programs.
struct SpotFilter {
    MapFilter map;                   ///< band, mode and places
    long long maxAge = 0;            ///< seconds; 0 any age
    std::set<SpotSource> sources;    ///< empty: all
    std::set<std::string> programs;  ///< empty: all; "" stands for plain DX spots
    std::string onlyCall;            ///< only the spots of this station ("" all): who heard it
    std::vector<std::string> stations;  ///< only the spots of these stations, the ones on the air (none: any); as sameStation
    std::vector<std::string> spotters;  ///< only the spots these stations made, who heard them (none: any); as sameStation
    std::set<int> notDxcc;           ///< stations in these DXCC entities left out, by the country data (Only DX: yours)
};
/// A spot as the map's QSOs are, so the Map's place filters apply: its call, band, mode, its place when exact (the spot's
/// own, or a grid of 6 or more), and its POTA parks.
MapQso spotQso(const Spot &s, const CountryTable *countries);
/// The ages the Map's Last heard offers, in seconds, as the mapSpotsAgeAt setting indexes them: 1, 5, 10, 15 and 30 minutes, 1, 3,
/// 6, 12 and 24 hours.
inline constexpr long long kSpotAges[] = {60, 300, 600, 900, 1800, 3600, 10800, 21600, 43200, 86400};
/// The most spots the feeds keep for each mapSpotsKept choice: none (no limit), then 100,000, 50,000, 20,000 and 5,000.
inline constexpr size_t kSpotsKept[] = {0, 100000, 50000, 20000, 5000};
/// A report turned around, as Who hears shows it: the station that heard it (the spotter) is the station, and the one heard its
/// one spotter; said as "heard", never "spotted by" (hearer); its key ends "|rx".
Spot turnedAround(Spot s);
/// Whether the filter keeps the spot at `now` (Unix seconds); `parks` serves the place filters' parks. With Who hears (onlyCall)
/// the place filters test the stations that heard it (turnedAround), and Stations spotted, naming the station again, is left out.
bool spotMatches(const SpotFilter &f, const Spot &s, long long now, const CountryTable *countries, const PotaParks *parks);

// MARK: - The running list

/// The spots a feed has given, by key: a spot given again replaces the one before, spots older than the age are dropped,
/// and the list keeps at most `limit`, the newest.
class SpotList {
public:
    /// An empty list that keeps at most `limit` spots (0: no limit).
    explicit SpotList(size_t limit = 2000) : limit_(limit) {}
    /// Keeps at most `limit` spots from now on, the newest (0: no limit); the oldest beyond it go at once.
    void setLimit(size_t limit) {
        limit_ = limit;
        trim();
    }
    /// Adds a spot in time order, replacing one from the same source with the same key.
    void add(Spot s);
    /// Replaces every spot from `source` (a feed that sends its whole list each time); each is marked with `source`.
    void replace(SpotSource source, std::vector<Spot> spots);
    /// Drops the spots older than `maxAge` seconds at `now` (0 or less: none); a spot without a time stays.
    void prune(long long now, long long maxAge);
    /// Drops every spot from `source`.
    void clear(SpotSource source);
    /// The spots, newest first.
    const std::vector<Spot> &spots() const { return spots_; }

private:
    void trim();
    size_t limit_;
    std::vector<Spot> spots_;  // newest first
};

/// A spot as the QSO panel's fields: CALL, FREQ, BAND, MODE and SUBMODE, and its program's fields (SIG, SIG_INFO,
/// POTA_REF, WWFF_REF...) as the Spots panel gives them; any other spot (a DX cluster's, PSKReporter's, WSJT-X's or
/// Spothole's without a program) adds GRIDSQUARE when it says where the station is.
std::vector<std::pair<std::string, std::string>> spotQsoFields(const Spot &s);

/// One spot per station and band, the newest: what the map marks.
std::vector<Spot> latestPerStation(const std::vector<Spot> &spots);

// MARK: - DX cluster

/// A telnet byte stream (RFC 854, https://www.rfc-editor.org/rfc/rfc854) as text lines, as a DX cluster sends it. Every
/// option is refused once (IAC WILL x is answered IAC DONT x, IAC DO x IAC WONT x); subnegotiation (IAC SB ... IAC SE) and
/// other commands are skipped. CR LF, LF or CR ends a line; other control characters (a bell) and bytes above 126 are
/// dropped, and a line longer than `limit` is cut there.
class TelnetLines {
public:
    /// A reader that cuts lines at `limit` characters.
    explicit TelnetLines(size_t limit = 1024) : limit_(limit) {}
    /// Complete lines go to `lines`; what to send back (the refusals) is added to `reply`. Either may be null.
    void feed(std::string_view bytes, std::vector<std::string> *lines, std::string *reply);
    /// The unfinished line: a prompt ends without a line break ("login: ").
    const std::string &pending() const { return line_; }
    /// A prompt was answered: what follows starts a line of its own.
    void clearPending() { line_.clear(); }

private:
    enum class State { Text, Iac, Option, Sub, SubIac } state_ = State::Text;
    unsigned char verb_ = 0;
    size_t limit_;
    bool cr_ = false;
    std::string line_;
    std::set<int> refused_;  // (verb << 8) | option, each refused once
};

/// A DX cluster's spot line, as DXSpider writes it (perl/DXCommandmode.pm format_dx_spot, read 2026-10-19 on its official
/// mirror github.com/EA3CV/dxspider, mojo branch):
///   DX de G4XYZ:     14285.0  M0TRT/P      SSB POTA GB-0001 tnx 73         1234Z
///   DX de DJ9IE-#:    14034.9 UN7BBD       CW   4dB Q:5*+              17 1444Z 14
/// The spotter and its colon, the frequency in kHz, the call, the comment, the time HHMMZ (UTC), and an optional slot a
/// node may add: the spotter's grid (with the station's in the comment's last word), CQ or ITU zones, or US states. Columns
/// aren't fixed (long calls squeeze them), so it is read by words. A skimmer (RBN) spotter ends "-#". The mode is the
/// comment's first word that names one (RBN puts it first); the signal report "4dB" or "15 dB" is kept. The date is
/// today's, or yesterday's for a time more than 10 minutes ahead of `now`. A node's prompt may come first on the line (it
/// ends without a line break): the spot is read from "DX de " within the first 200 characters. False for any other line
/// (WWV, WCY, announcements, chat, prompts).
bool parseClusterSpot(std::string_view line, long long now, Spot *out);

/// What a cluster's text asks for: its login prompt ("login: ", RBN's "...call:"), a password (ADIF Lint doesn't log in
/// with one), or a refused login ("Sorry ... is an invalid callsign"). A prompt has no line end: pass the unfinished line
/// (TelnetLines::pending) as well as lines.
enum class ClusterPrompt { None, Login, Password, Refused };
/// What `text` (a line, or the unfinished one) asks for.
ClusterPrompt clusterPrompt(std::string_view text);

// MARK: - PSKReporter and ClubsOTA

/// PSKReporter's reception reports (https://retrieve.pskreporter.info/query, documented on pskreporter.info/pskdev.html,
/// read 2026-10-19 and 2026-10-20): <receptionReport receiverCallsign="KB1MBX" receiverLocator="FN42hn"
/// senderCallsign="N1DQ" frequency=14070987 flowStartSeconds=.../>, the frequency in Hz and the time in Unix seconds;
/// mode, senderLocator and sNR when they're there (the page's sample shows neither quotes everywhere nor these, so both
/// forms are read). A report is a spot of its sender (activator, grid) by its receiver (spotter, spotterGrid), as a spot
/// site would give it; when the sender is `me` it is your own signal, marked heardMe, and its receivers are the stations
/// that heard you. At most `limit`; `out` is cleared first. False, with why, when the text isn't PSKReporter's answer.
bool parsePskReports(std::string_view xml, std::vector<Spot> *out, std::string *why, size_t limit = 2000, std::string_view me = "");
/// ClubsOTA's spots (https://clubsota.app/api/docs and live GETs, read 2026-11-07): GET /api/v1/spots (its own and the
/// RBN's) or /spots/board (with POTA's, one each), public, {"ok": true, "data": {"spots": [...], "count"...}}, each with
/// id, activator_callsign, park_reference, park_name, location_desc ("US-NC"), latitude, longitude, frequency (MHz,
/// "14.074"), mode, comments, spotter_callsign, source_label ("POTA", "ClubsOTA"), is_qrt, first_spotted_at and
/// last_spotted_at ("2026-11-07 16:48:23": UTC, as its age_seconds against meta.updated_at shows) and club_name. Each a
/// spot of ClubsOTA (program POTA: its references are POTA's), at its park; QRT ones left out; added to `*out` (which
/// mustn't be null), newest first. False, with why, when the text isn't ClubsOTA's answer.
bool parseClubsotaSpots(std::string_view json, std::vector<Spot> *out, std::string *why);
/// What to ask PSKReporter for: the reports with a callsign on either side (who heard you, and what your station reported
/// hearing: `callsign=`), or with either station in a grid square (`callsign=` with `modify=grid`), both documented on its
/// developer page.
enum class PskQuery { Callsign, Grid };
/// The query for the last `seconds` (a minute to 24 hours), reports only, at most 1,000 of them (`rptlimit`: a square's
/// hour can be 1,500 reports, 600 KB), with `appcontact` when given (PSKReporter's author asks for an address to reach
/// whoever queries). A grid is cut to its 4-character square.
/// Re-read 2026-11-07 (pskreporter.info/pskdev, undated): unchanged for what is used here. The page also offers
/// `lastseqno` ("records with a sequence number greater than or equal to this"; "The last sequence number in the database
/// is returned on each response"), but doesn't name the element that returns it, so it isn't used until a real reply
/// shows it. The author may "block or rate limit anybody who imposes a significant load" and may ask frequent users to
/// enable compression (NSURLSession asks for gzip by default).
std::string pskQueryUrl(std::string_view callOrGrid, PskQuery query, long long seconds, std::string_view appcontact);

// MARK: - PSKReporter's live feed

// PSKReporter's live feed, MQTT 3.1.1 over TCP (https://www.mqtt.pskreporter.info/, read 2026-10-28; mqtt.pskreporter.info
// :1883 plain, :1884 TLS): every report as it is made, on topics
// pskr/filter/v2/{band}/{mode}/{tx call}/{rx call}/{tx grid}/{rx grid}/{tx dxcc}/{rx dxcc} (grids of 4 characters), each
// payload one report as JSON: f (Hz), md, rp (dB), t (Unix seconds), sc and sl (sender), rc and rl (receiver), b (band).
// Only what a client needs of MQTT is here: CONNECT, SUBSCRIBE (QoS 0), PINGREQ and reading what the broker sends.

/// A CONNECT packet (MQTT level 4, clean session), the client id cut to 64 bytes.
std::string mqttConnect(std::string_view clientId, int keepAliveSeconds);
/// A SUBSCRIBE packet for the topics, each at QoS 0.
std::string mqttSubscribe(int packetId, const std::vector<std::string> &topics);
/// A PINGREQ packet.
std::string mqttPing();
/// One packet the broker sent.
struct MqttPacket {
    int type = 0;  ///< 2 CONNACK, 3 PUBLISH, 9 SUBACK, 13 PINGRESP...
    int flags = 0;  ///< the fixed header's low four bits
    std::string body;  ///< what follows the fixed header
};
/// A byte stream as packets; a packet longer than `limit` is skipped, and `broken` is set for a length that isn't valid.
class MqttPackets {
public:
    /// A reader that skips packets longer than `limit` bytes.
    explicit MqttPackets(size_t limit = 65536) : limit_(limit) {}
    /// Adds the bytes; each packet they complete goes to `out` (which may be null). Nothing is read once broken.
    void feed(std::string_view bytes, std::vector<MqttPacket> *out);
    /// A length wasn't valid: the stream can't be read further.
    bool broken() const { return broken_; }

private:
    std::string buf_;
    size_t limit_;
    size_t skip_ = 0;
    bool broken_ = false;
};
/// A QoS 0 PUBLISH's topic and payload (false for a malformed or QoS 1/2 one).
bool mqttPublish(const MqttPacket &p, std::string *topic, std::string *payload);
/// The topics that bring the reports of a station (either side of the path): one for it as the sender, one as the
/// receiver. "/" in a call is "_" in a topic.
std::vector<std::string> pskTopicsForCall(std::string_view call);
/// The topics for the reports with either station in a 4-character grid square (a longer grid is cut; none for shorter).
std::vector<std::string> pskTopicsForGrid(std::string_view grid);
/// PSKReporter can't be asked for a state or a section, only for a callsign or a 4-character square (the live feed also
/// by DXCC), so those are asked as the squares over the area and the reports kept to those with a station in it
/// (pskInArea).
struct PskArea {
    std::set<std::string> states;       ///< postal codes
    std::vector<std::string> squares;   ///< 4-character squares that hold part of it
    /// No states or no squares: nothing to ask for.
    bool empty() const { return states.empty() || squares.empty(); }
};
/// The US state `grid` (4 or more characters) is in, by its centre; "" when none.
std::string pskStateOfGrid(std::string_view grid);
/// A state's area (postal code, as "WI"); empty when it is not a state of the Map.
PskArea pskAreaForState(std::string_view state);
/// The region of an ARRL section ("WI", "EMA", "STX"): its ARRL division's states, the states a split section is in
/// included. With no section, the divisions `state` is in. Empty when none.
PskArea pskAreaForSection(std::string_view section, std::string_view state = "");
/// Whether the sender or the receiver of a report is in the area, by the state of its grid.
bool pskInArea(const PskArea &area, const Spot &s);
/// The topics for the reports with either station in any of the squares.
std::vector<std::string> pskTopicsForSquares(const std::vector<std::string> &squares);
/// One report's payload as a spot of its sender by its receiver (as parsePskReports gives it); `me` marks your own
/// signal. False when it isn't a usable report.
bool parsePskLive(std::string_view payload, Spot *out, std::string_view me = "");

// MARK: - WSJT-X

/// WSJT-X's UDP messages as spots of what this station hears, with who it hears working whom
/// (https://github.com/WSJTX/wsjtx Network/NetworkMessage.hpp: Status 1 gives the dial frequency, mode and DE call and
/// grid; Decode 2 gives the message heard). A decode "CQ K1ABC FN42" is K1ABC calling; "W9XYZ K1ABC -10" is K1ABC working
/// W9XYZ: a spot of K1ABC, heard by your station, the comment saying who it is working ("working W9XYZ"). Only new,
/// on-air decodes count, once a Status has given the frequency; up to 16 instances are told apart by their ids.
class WsjtxHeard {
public:
    /// One datagram; the spots it gives are added to *out. `now`: Unix seconds.
    void feed(std::string_view bytes, long long now, std::vector<Spot> *out);

private:
    struct Rig {
        double hz = 0;
        std::string mode, call, grid;
    };
    std::map<std::string, Rig> rigs_;
};

// MARK: - As spots show them

/// A spot's frequency in kHz from Hz, as spots show it: "14074", "7032.5"; "" for none.
std::string spotKhz(double hz);
/// HH:MM UTC of a Unix time; "" for 0 or less.
std::string spotTime(long long epoch);
/// A UTC time as the spot sites write it, "2026-10-07T21:11:57", "2026-10-08 00:30:18" or with "Z" or "+00:00" after it,
/// as Unix seconds; 0 when it isn't one.
long long spotEpoch(std::string_view utc);

/// A signal report in a spot's comment, as skimmers write it: "20 dB" or "4dB" ("CW 20 dB 25 WPM CQ"), with an optional
/// sign; the first one. False when the comment has none. Spothole has no field for it (its apidocs, read 2026-10-20), so
/// its RBN spots' reports come from here too.
bool commentReport(std::string_view comment, int *snr);
/// Spotting a QSO you logged on a DX cluster, as DXSpider takes it ("dx (frequency) (callsign) (remarks)", the frequency
/// in kHz; the station "you have worked or heard, (ie not your own callsign!)", dxcluster.org user manual section 4, read
/// 2026-10-20): "dx 14074.0 K1ABC FT8". Empty when the call is yours (in any portable form), isn't a callsign, or the
/// frequency isn't one. The remarks are cut to 30 printable characters.
std::string clusterSpotCommand(std::string_view call, double khz, std::string_view remarks, std::string_view myCall);
/// The same station: the longest part of each call between "/" (K1ABC/P is K1ABC, VE3/K1ABC too), a node's suffix
/// ("-2") left off.
bool sameStation(std::string_view a, std::string_view b);
/// What a node said after a spot was posted.
enum class ClusterPostAnswer { None, Accepted, Refused };
/// Accepted when the node echoes the spot ("DX de <you>: ... <call>"), Refused on another line saying sorry, not allowed,
/// not registered, registration, invalid or error; else None.
ClusterPostAnswer clusterPostAnswer(std::string_view line, std::string_view myCall, std::string_view call, long long now);
/// The spot comment for a logged QSO, as hunters write it: its program and reference first ("POTA US-1234"), then its
/// mode (the SUBMODE when there is one): "POTA US-1234 SSB", "FT8".
std::string qsoSpotComment(const FieldList &fields);
/// How long ago a spot was made: "just now" under a minute, else "{n} min"; "" when the source doesn't say when.
std::string spotAge(long long epoch, long long now);
/// A signal report as the spot sites write it: "+1 dB", "-12 dB"; "" without one.
std::string spotSnr(const Spot &s);
/// Which details the Map's label shows under a spot's call, as Map Display chooses.
struct SpotLabel {
    bool mode = true, khz = false, age = true, snr = true, time = false;
};
/// The details chosen and known, " · " between them: its mode, frequency, when it was last heard ("14:32Z", UTC), how
/// long ago it was spotted and its signal report ("FT8 · 14074 kHz · 3 min · -12 dB"); "" when none is.
std::string spotLabelDetails(const Spot &s, const SpotLabel &show, long long now);

}  // namespace adif
