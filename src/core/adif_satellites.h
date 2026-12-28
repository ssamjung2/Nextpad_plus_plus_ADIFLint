// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The amateur satellites for the Interactive Map: their elements as CelesTrak's OMM (CSV) gives them, placed at a time by SGP4
// (Vallado et al., AIAA 2006-6753: third_party/sgp4, unchanged), where they are over the Earth, how they look from your station,
// their footprint and their passes; and SatNOGS DB's transmitters (CC BY-SA 4.0, fetched while running, never bundled).
//
// Frames:   SGP4 gives TEME; Greenwich mean sidereal time turns it to the Earth (polar motion left out: metres, not degrees).
// Earth:    WGS-72's ellipsoid (a 6,378.135 km, f 1/298.26), SGP4's own, for the sub-point and the look angles (T.S. Kelso,
//           "Orbital Coordinate Systems", Parts II and III, Satellite Times 1995–96, celestrak.org/columns).
#pragma once

#include <map>
#include <memory>
#include <string>
#include <string_view>
#include <vector>

namespace adif::sat {

/// One satellite's mean elements, as CelesTrak's OMM CSV gives them (degrees, revolutions a day, TLE's conventions).
struct Elements {
    std::string name;          ///< OBJECT_NAME, CelesTrak's ("OSCAR 7 (AO-7)")
    std::string objectId;      ///< OBJECT_ID, the international designator ("1974-089B")
    long long catalog = 0;     ///< NORAD_CAT_ID: up to nine digits (five-digit numbers ran out on 2026-07-11)
    double epochJd = 0;        ///< EPOCH, a Julian date (UTC)
    double meanMotion = 0;     ///< MEAN_MOTION, revolutions a day
    double eccentricity = 0;   ///< ECCENTRICITY
    double inclination = 0;    ///< INCLINATION, degrees
    double raan = 0;           ///< RA_OF_ASC_NODE, degrees
    double argPerigee = 0;     ///< ARG_OF_PERICENTER, degrees
    double meanAnomaly = 0;    ///< MEAN_ANOMALY, degrees
    double bstar = 0;          ///< BSTAR, per Earth radius
    double meanMotionDot = 0;  ///< MEAN_MOTION_DOT, revolutions a day squared (half the rate, as a TLE has it)
    double meanMotionDdot = 0; ///< MEAN_MOTION_DDOT, revolutions a day cubed (a sixth of it)
    int ephemerisType = 0;     ///< EPHEMERIS_TYPE: 0 is SGP4's; another isn't placed
};

/// The rows of CelesTrak's OMM CSV, by its header's names (any order). A row it can't read is left out, said in `problems`.
std::vector<Elements> parseOmmCsv(std::string_view csv, std::vector<std::string> *problems = nullptr);

/// What CelesTrak's satellite catalog (SATCAT) says of a satellite.
struct CatalogEntry {
    std::string launched;  ///< LAUNCH_DATE, "1974-11-15"; "" when it has none
    char status = '?';     ///< OPS_STATUS_CODE: + working, P partly, B standby, S spare, X extended mission, - not working, D decayed, ? unknown
};
/// The catalog's CSV by catalog number. A row with no catalog number is left out.
std::map<long long, CatalogEntry> parseCatalog(std::string_view csv);
/// What operators told AMSAT of one of a satellite's modes over some days (status.amsat.org, CC BY 4.0), as numbers of reports.
struct Heard {
    long long catalog = 0;  ///< norad_cat_id, 0 when AMSAT has none
    std::string name;       ///< "AO-7"
    std::string mode;       ///< "V/a"
    int heard = 0;          ///< Heard, and Crew Active
    int telemetry = 0;      ///< Telemetry Only
    int notHeard = 0;       ///< Not Heard
    std::string last;       ///< when it was last heard, its telemetry too: "2026-12-28T04:45:00Z", "" never
};
/// AMSAT's summary.php, a row a mode, numbered from its catalog.php; empty when the summary isn't one.
std::vector<Heard> parseAmsat(std::string_view summaryJson, std::string_view catalogJson);
/// The satellites in AMSAT's catalog.php that have a catalog number, by it, with the name operators use ("SO-131").
std::map<long long, std::string> parseAmsatSatellites(std::string_view catalogJson);

/// Whether a satellite can be used. Unknown: nothing says yet. NotHeard: listed as working, but operators don't hear it.
enum class State { Unknown, Active, Partial, Telemetry, NotHeard, Inactive };
/// Its state. What operators report comes first: a mode works when at least as many heard it as not; every mode reported working is
/// Active, some of them or fewer reports for than against Partial, telemetry alone Telemetry, and two or more reports of not hearing it
/// NotHeard (one may be a poor pass). With no such reports, from the lists: the catalog's code ('?' none) and whether SatNOGS lists a
/// working transmitter (`known`: its list has come). The lists alone won't do: they call long silent ones working (AO-91, 2026-12-28).
State stateOf(char catalogStatus, bool known, bool transmits, const std::vector<Heard> &reports = {});
/// Whether a satellite was released from the ISS: its international designator is the station's launch (1998-067) and not the
/// station itself (1998-067A), so the catalog gives the station's launch date for it, not its own.
bool releasedFromIss(std::string_view objectId);
/// The year of launch an international designator says ("1974-089B": "1974"); "" when it isn't one.
std::string launchYear(std::string_view objectId);

/// The name amateurs know a satellite by, from CelesTrak's: the part in brackets when it is a designator (letters, a hyphen or
/// not, digits: "OSCAR 7 (AO-7)" → "AO-7"), else the part before ("ISS (ZARYA)" → "ISS"); ES'HAIL 2 is QO-100 and the RS-44
/// rocket body's record RS-44.
std::string shortName(std::string_view celestrak);

/// A Julian date from a UTC calendar time.
double julianDate(int year, int month, int day, int hour, int minute, double second);
/// A Julian date from an ISO 8601 UTC time ("2026-12-26T19:10:44.870880", a trailing Z allowed); false when it isn't one.
bool parseIsoTime(std::string_view iso, double *jd);
/// The Julian date of a Unix time (seconds since 1970, UTC).
inline double julianOfUnix(double unix) { return unix / 86400.0 + 2440587.5; }
/// Greenwich mean sidereal time at a Julian date (UT1, taken as UTC), radians 0 to 2π (IAU 1982, as SGP4 uses).
double gmst(double jd);

/// A point over the Earth: geodetic latitude and longitude in degrees (east positive, -180 to 180), height above the ellipsoid in km.
struct Geo {
    double lat = 0, lon = 0, heightKm = 0;
};
/// How a satellite looks from a station: azimuth from north and elevation in degrees, the range in km and how fast it changes (km/s,
/// positive going away).
struct Look {
    double azimuth = 0, elevation = 0, rangeKm = 0, rangeRateKmS = 0;
};

/// A satellite set up for SGP4 from its elements. Copies share nothing that changes.
class Orbit {
public:
    explicit Orbit(const Elements &elements);
    ~Orbit();
    Orbit(const Orbit &other);
    Orbit &operator=(const Orbit &other);
    /// SGP4 took the elements (an ephemeris type of 0, an orbit that doesn't start under the ground).
    bool ok() const;
    /// The orbit's period in minutes, from its mean motion.
    double periodMinutes() const;
    /// Its position (km) and velocity (km/s) in TEME at a Julian date; false when SGP4 can't (decayed, or the elements broke down).
    bool teme(double jd, double r[3], double v[3]) const;
    /// The point under it at a Julian date (its height too); false as teme.
    bool where(double jd, Geo *out) const;
    /// How it looks from `station` (its height in km) at a Julian date; false as teme.
    bool look(double jd, const Geo &station, Look *out) const;

private:
    struct State;
    std::unique_ptr<State> state_;
};

/// The point under a TEME position at a Julian date: Kelso's iteration for the geodetic latitude on WGS-72.
Geo subPoint(const double r[3], double jd);
/// A TEME position turned with the Earth at a Julian date, in km from its middle: x toward 0 N 0 E, y toward 0 N 90 E, z north.
void earthFixed(const double r[3], double jd, double out[3]);
/// How a TEME position and velocity look from `station` at a Julian date (the topocentric-horizon frame, Kelso Part II, on WGS-72).
Look lookFrom(const Geo &station, const double r[3], const double v[3], double jd);
/// A station's TEME position (km) at a Julian date, on WGS-72.
void stationTeme(const Geo &station, double jd, double out[3]);

/// The footprint's radius over the ground in km: where a satellite `heightKm` up is above `minElevation` degrees (0: the horizon),
/// on a sphere of the Earth's mean radius: R·(arccos(R·cos ε / (R + h)) − ε).
double footprintKm(double heightKm, double minElevation = 0);

/// A pass over a station: when it rises, is highest and sets (Julian dates), how high and where it rises and sets (degrees).
struct Pass {
    double rise = 0, highest = 0, set = 0;
    double maxElevation = 0, riseAzimuth = 0, setAzimuth = 0;
    bool upAtStart = false;  ///< up when the search began: `rise` is then that time
};
/// The passes over `station` that end after `fromJd` and rise within `hours`, at most `most`, above `minElevation` degrees at their
/// highest: found by stepping a minute at a time (less near the horizon) and refining each crossing to a second.
std::vector<Pass> passes(const Orbit &orbit, const Geo &station, double fromJd, double hours, size_t most = 8, double minElevation = 0);

/// One of a satellite's transmitters, as SatNOGS DB lists it (frequencies in Hz, 0 when none).
struct Transmitter {
    long long catalog = 0;      ///< norad_cat_id
    std::string description;    ///< "Mode V/U FM Voice CTCSS 67.0 Hz"
    std::string type;           ///< Transmitter, Transceiver or Transponder
    std::string mode;           ///< the downlink's ("FM", "USB", "BPSK"…)
    std::string uplinkMode;     ///< the uplink's, "" when none
    std::string status;         ///< active, inactive, invalid
    long long uplinkLow = 0, uplinkHigh = 0, downlinkLow = 0, downlinkHigh = 0;
    double baud = 0;
    bool alive = false;         ///< SatNOGS's: it is still heard
    bool invert = false;        ///< a transponder that turns the band over (LSB up, USB down)
};
/// SatNOGS DB's transmitters answer (a JSON array); a member it can't read is left out, said in `problems`.
std::vector<Transmitter> parseSatnogsTransmitters(std::string_view json, std::vector<std::string> *problems = nullptr);

/// What a satellite can be worked with, as bits: an FM repeater (FM with an uplink), a linear transponder (a band of frequencies down),
/// a digipeater of APRS (SatNOGS calls it so, or 1200-baud AFSK on 145.825 MHz, the channel the ISS and others share), another
/// data mode with an uplink. A beacon or telemetry alone is none of them.
enum Kind : unsigned { kFm = 1, kLinear = 2, kDigital = 4, kAprs = 8 };
/// A transmitter's kind; 0 for one that can't be worked.
unsigned kindOf(const Transmitter &transmitter);
/// Every kind among a satellite's transmitters.
unsigned kindsOf(const std::vector<Transmitter> &transmitters);
/// The transmitter to name first: a linear transponder, else FM, else APRS, else another digipeater, else the first with a downlink; null when none.
const Transmitter *mainTransmitter(const std::vector<Transmitter> &transmitters);
/// A frequency or a band of them in MHz ("436.795", "435.610–435.670"), "" for none.
std::string mhzText(long long lowHz, long long highHz = 0);
/// A satellite's name to compare by: capitals and digits alone ("ao 7", "AO-7" → "AO7"), and ARISS, LoTW's name for it, as the ISS.
std::string nameKey(std::string_view name);

/// Where the satellites' data comes from: CelesTrak's elements, SatNOGS DB's transmitters, CelesTrak's catalog (launch
/// dates, states), AMSAT's reports of what is heard and its list of satellites (their catalog numbers); More: CelesTrak's
/// elements for those of AMSAT's that its amateur group lacks.
enum class Source { Elements, Transmitters, Catalog, Reports, ReportNames, More };
/// When `source` may be asked again (seconds since 1970) after answering `httpStatus` (0: no answer came) at `now`. CelesTrak checks
/// for new elements every 2 hours and asks clients to stop on errors, waiting 15 minutes after a 500 or 503; SatNOGS's list changes
/// slowly and is big, so once a day, as are the catalog (launch dates and states) AMSAT's
/// list and the elements asked for one by one; AMSAT's reports once an hour (it asks for 5 minutes at least, and to be left alone for a while on errors). No answer at all (no network) is tried again in 10
/// minutes.
long long askAgainAt(Source source, int httpStatus, long long now);

}  // namespace adif::sat
