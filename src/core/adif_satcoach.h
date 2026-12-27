// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// Working an amateur satellite: how far Doppler moves its signals, its orbit in words, the ADIF fields of a QSO through it, and what
// Operating Aids (Elmer) say of it: its pass over your station and the steps for its kind (FM, linear, digital). Nothing is fetched.
//
// Doppler:  first order, f·v/c, from SGP4's range rate (adif_satellites.h): higher while it comes towards you (SSTV Handbook, PDF p.88).
// Practice: an FM downlink on 435 MHz starts high and steps down 5 kHz at a time (Yaesu FT-817 manual, PDF p.79–80; AMSAT-UK's SO-50
//           page); on a linear transponder only the higher band is tuned (KB5MU, "One True Rule", AMSAT), listening to your own
//           downlink (SSTV Handbook, PDF p.89).
#pragma once

#include "adif_satellites.h"

#include <string>
#include <string_view>
#include <utility>
#include <vector>

namespace adif::sat {

/// How far Doppler moves a signal of `hz` between a satellite and a station whose range changes by `rangeRateKmS` (positive going
/// away): Hz, positive while it comes towards you.
double dopplerHz(double hz, double rangeRateKmS);

/// The letter of a frequency's satellite band: V (2 m), U (70 cm), L (23 cm), S (13 cm), C (6 cm), X (3 cm), K (1.25 cm), R (6 mm), as
/// the SSTV Handbook's table 8.5 (PDF p.89) and AMSAT's list have them; "" for another, 10 m too, where the two differ (H and A).
std::string bandLetter(long long hz);
/// SAT_MODE for a transmitter, its uplink's letter and its downlink's ("V/U"); "" when either has none. ADIF lists no values for it.
std::string satMode(const Transmitter &transmitter);
/// The CTCSS tone a transmitter's description asks for ("67.0"), "" when it names none.
std::string toneOf(const Transmitter &transmitter);

/// The transmitter to work a satellite by: mainTransmitter, but the kind `mode` (New QSO's MODE) is for, when it has one: FM's
/// repeater for FM, the transponder for SSB and CW.
const Transmitter *transmitterFor(const std::vector<Transmitter> &transmitters, std::string_view mode);
/// The fields of a QSO by the satellite `name` (amateurs' name; the ISS is ARISS, as LoTW has it): PROP_MODE, SAT_NAME, and from
/// `transmitter` (null: not known) SAT_MODE, BAND, BAND_RX, FREQ, FREQ_RX and MODE. A linear transponder's FREQ and FREQ_RX are empty:
/// where in its band you are only you know. `mode`: New QSO's, kept when the transmitter carries it (CW on a transponder).
std::vector<std::pair<std::string, std::string>> qsoFields(std::string_view name, const Transmitter *transmitter, std::string_view mode);

/// An orbit's lowest and highest heights over the Earth's equatorial radius, km, from its mean motion and eccentricity (Kepler's third
/// law, WGS-72's constants).
struct Heights {
    double lowest = 0, highest = 0;
};
Heights heightsOf(const Elements &elements);

/// A direction in the language shown: one of eight ("NW"), from degrees from north.
std::string direction(double azimuth);

/// What is known of the satellite in hand.
struct InHand {
    std::string name;                              ///< amateurs' name
    const Orbit *orbit = nullptr;                  ///< null: its orbit isn't known here
    const std::vector<Transmitter> *transmitters = nullptr;  ///< those still heard; null: not known
    std::string mode;                              ///< New QSO's MODE, "" none
    bool home = false;                             ///< your station's place is known
    Geo station;                                   ///< where it is
    double now = 0;                                ///< a Julian date
};
/// What Elmer says of it.
struct Coaching {
    std::vector<std::string> facts;  ///< its pass over your station, the first the one to lead with
    std::vector<std::string> steps;  ///< how to work it, in order
    size_t next = 0;                 ///< the step for now: the first before a pass, Doppler's during it
};
/// The coaching for now. `pass`: the pass that is on or comes next (null: none in the time looked at); a set of 0: always up.
Coaching coach(const InHand &satellite, const Pass *pass);
/// The pass that is on at `now`, else the next within a day; false when none. One that is on is given from its rise (up to two hours
/// back), so its highest and where it rose are the pass's own.
bool passAt(const Orbit &orbit, const Geo &station, double now, Pass *pass);

}  // namespace adif::sat
