// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// Reference tables for Operating Aids: see adif_reference.h. Its parts: the Q-codes, the ITU Regions, and the band plans.
#include "adif_reference.h"

#include "adif_i18n.h"
#include "adif_spec.h"

#include <algorithm>
#include <array>
#include <cmath>

namespace adif::reference {

// MARK: - Q-codes

// The twenty codes of the IARU's Table 10-A, each checked against ITU-R M.1172-0, which defines them. The two differ on one: QSX is
// "I am listening … on …" to the ITU, "Listen on …" to the IARU; the ITU's is here. Left out, as the IARU's table does: QRQ, QSK,
// QSP, QTC and the rest of M.1172's list.
const std::vector<QCode> &qCodes() {
    static const std::vector<QCode> all = {
        {"QRG", N_("Your exact frequency is …")},
        {"QRK", N_("Your signals' readability is … (1 bad to 5 excellent)")},
        {"QRL", N_("I am busy; the frequency is in use")},
        {"QRM", N_("I have interference from other signals")},
        {"QRN", N_("I have static")},
        {"QRO", N_("Increase your power")},
        {"QRP", N_("Decrease your power")},
        {"QRS", N_("Send more slowly")},
        {"QRT", N_("Stop sending")},
        {"QRU", N_("I have nothing for you")},
        {"QRV", N_("I am ready")},
        {"QRX", N_("I will call you again at …; wait")},
        {"QRZ", N_("You are being called by …")},
        {"QSB", N_("Your signals are fading")},
        {"QSL", N_("I confirm I have received it")},
        {"QSO", N_("I can reach … directly; a contact")},
        {"QSX", N_("I am listening to … on …")},
        {"QSY", N_("Change to another frequency, or to …")},
        {"QTH", N_("My location is …")},
        {"QUF", N_("I have received the distress signal of …")},
    };
    return all;
}

const Source &qCodesSource() {
    static const Source s = {"IARU, Ethics and Operating Procedures for the Radio Amateur, 4th edition 4.2.0, Table 10-A", "July 2026",
                             "https://www.iaru-r1.org/on-the-air/eop/", "2026-12-13"};
    return s;
}
const Source &qCodesMeaningSource() {
    static const Source s = {"Recommendation ITU-R M.1172-0", "October 1995", "https://www.itu.int/rec/R-REC-M.1172-0-199510-I/en", "2026-12-13"};
    return s;
}

// MARK: - The Regions

namespace {

constexpr double kDegree = 3.14159265358979323846 / 180;

// The longitude at which the great circle from one point to another crosses a latitude between theirs (degrees). The arcs here are
// short and cross each latitude once, so the arc is halved until the latitude is met.
double longitudeAt(double lat, double lat1, double lon1, double lat2, double lon2) {
    using Vector = std::array<double, 3>;
    auto at = [](double la, double lo) {
        return Vector{std::cos(la * kDegree) * std::cos(lo * kDegree), std::cos(la * kDegree) * std::sin(lo * kDegree), std::sin(la * kDegree)};
    };
    Vector north = at(lat1, lon1), south = at(lat2, lon2), middle{};  // lat1 is the northern end
    for (int i = 0; i < 40; ++i) {
        double length = 0;
        for (size_t k = 0; k < 3; ++k) middle[k] = north[k] + south[k], length += middle[k] * middle[k];
        for (double &x : middle) x /= std::sqrt(length);
        (std::asin(middle[2]) / kDegree > lat ? north : south) = middle;
    }
    return std::atan2(middle[1], middle[0]) / kDegree;
}

constexpr double kCancer = 23.4364;  // the Tropic of Cancer's latitude

// The Radio Regulations' lines between the Regions (Article 5, as 47 CFR 2.104(b)(4) restates it; ecfr.gov, read 2026-12-13).
double lineA(double lat) { return lat >= 40 ? 40 : lat > kCancer ? longitudeAt(lat, 40, 40, kCancer, 60) : 60; }
double lineB(double lat) {
    return lat >= 72 ? -10 : lat > 40 ? longitudeAt(lat, 72, -10, 40, -50) : lat > -10 ? longitudeAt(lat, 40, -50, -10, -20) : -20;
}
// Line C, in degrees west of Greenwich as a longitude down to -195 (165 East). Bering Strait's boundary is at 168°58'.
double lineC(double lat) {
    if (lat >= 65.5) return -168.97;
    if (lat < 10) return -120;
    double lon = lat > 50 ? longitudeAt(lat, 65.5, -168.97, 50, 165) : longitudeAt(lat, 50, 165, 10, -170);
    return lon > 0 ? lon - 360 : lon;
}

// Whole in one Region whichever side of the lines they lie (2.104(b)(1) and (3)), by DXCC entity: Armenia, Azerbaijan, Russia (its
// four entities), Georgia, Kazakhstan, Mongolia, Uzbekistan, Kyrgyzstan, Tajikistan, Turkmenistan, Turkey, Ukraine; and Iran.
constexpr int kWholeInRegion1[] = {14, 18, 54, 15, 126, 61, 75, 130, 363, 292, 135, 262, 280, 390, 288};
constexpr int kIran = 330, kAntarctica = 13;

}  // namespace

int ituRegion(const CountryInfo &entity) {
    if (!entity.dxcc || entity.dxcc == kAntarctica) return 0;  // Antarctica is in all three
    if (entity.dxcc == kIran) return 3;
    if (std::find(std::begin(kWholeInRegion1), std::end(kWholeInRegion1), entity.dxcc) != std::end(kWholeInRegion1)) return 1;
    const double lat = entity.lat, lon = entity.lon;
    if (lon >= lineB(lat) && lon < lineA(lat)) return 1;
    const double west = lineC(lat);  // Region 2 from line C east to line B; past 180° line C is at the other end of the longitudes
    if (lon < lineB(lat) && lon >= west) return 2;
    if (west < -180 && lon >= west + 360) return 2;
    return 3;
}

// MARK: - The band plans

const char *useText(Use use) {
    switch (use) {
        case Use::Cw: return N_("CW");
        case Use::Narrow: return N_("CW and narrow digital");
        case Use::Digital: return N_("CW and digital");
        case Use::AllDigital: return N_("All modes, digital first");
        case Use::Voice: return N_("CW and voice");
        case Use::All: return N_("All modes");
        case Use::WeakSignal: return N_("Weak-signal modes, 20 Hz wide");
        case Use::Beacons: return N_("Beacons: don't transmit");
        case Use::Satellites: return N_("Satellites");
        case Use::FmRepeaters: return N_("FM repeaters");
        case Use::Fm: return "FM";  // the mode's name, in every language
        case Use::Guard: break;
    }
    return N_("Guard channel: don't transmit");
}

const char *activityText(Activity a) {
    switch (a) {
        case Activity::QrpCw: return N_("QRP CW");
        case Activity::SlowCw: return N_("slow CW");
        case Activity::QrpVoice: return N_("QRP voice");
        case Activity::Qrp: return N_("QRP");
        case Activity::DigitalVoice: return N_("digital voice");
        case Activity::Images: return N_("images (SSTV)");
        case Activity::Emergency: return N_("emergencies");
        case Activity::DxVoice: return N_("DX voice");
        case Activity::Dx: return "DX";
        case Activity::Dxpeditions: return N_("DXpeditions");
        case Activity::Am: return "AM";
        case Activity::FmCalling: return N_("FM calling");
        case Activity::RttyDx: return N_("RTTY DX");
        case Activity::Ft8: return N_("FT8");
        case Activity::Wspr: break;
    }
    return "WSPR";
}

const Source &bandPlanSource(int region) {
    static const Source all[] = {
        {"IARU Region 1 HF Band Plan", "16 October 2020", "https://www.iaru-r1.org/wp-content/uploads/2021/06/hf_r1_bandplan.pdf", "2026-12-13"},
        {"IARU Region 2 Band Plan", "September 2020", "https://www.iaru-r2.org/wp-content/uploads/2020/02/IARU-Region-2-Band-plan.pdf", "2026-12-13"},
        {"IARU Region 3 Band Plan, R3-004 Rev. 2", "6 November 2024",
         "https://iaru-r3.org/wp-content/uploads/2025/01/R3-004-Band-Plans-IARU-Region-3.pdf", "2026-12-13"},
    };
    return all[std::clamp(region, 1, 3) - 1];
}

// Each region's plan as it prints it, 160 to 10 metres: the frequencies, what each segment is for, its centres of activity. Left out:
// the bands under 160 and above 10 metres; "contest preferred"; the +/- round a centre of activity; Region 3's JT65 frequencies and
// its "24960 kHz - Digital" (no mode said). Only Region 3's plan names frequencies for FT8 and WSPR. Region 2 prints 3600-3625 and
// 3600-3650, Region 1 3600-3620 and 3600-3650, Region 3 14070-14110 and 14100-14112, and 29510-29590 and 29520-29620: kept so
// (planLines says where the second starts).
const std::vector<BandPlan> &bandPlans() {
    using U = Use;
    using A = Activity;
    static const std::vector<BandPlan> all = {
        {1, "160m",
         {{1810, 1838, U::Cw}, {1838, 1840, U::Narrow}, {1840, 1843, U::AllDigital}, {1843, 2000, U::All}},
         {{1836, A::QrpCw}}},
        {1, "80m",
         {{3500, 3510, U::Cw, kDx}, {3510, 3560, U::Cw}, {3560, 3570, U::Cw}, {3570, 3580, U::Narrow}, {3580, 3590, U::Narrow},
          {3590, 3600, U::Narrow, kUnattended}, {3600, 3620, U::AllDigital, kUnattended}, {3600, 3650, U::All}, {3650, 3700, U::All},
          {3700, 3775, U::All}, {3775, 3800, U::All, kDx}},
         {{3555, A::SlowCw}, {3560, A::QrpCw}, {3630, A::DigitalVoice}, {3690, A::QrpVoice}, {3735, A::Images}, {3760, A::Emergency}}},
        {1, "60m", {{5351.5, 5354, U::Narrow}, {5354, 5366, U::All}, {5366, 5366.5, U::WeakSignal}}, {}},
        {1, "40m",
         {{7000, 7040, U::Cw}, {7040, 7047, U::Narrow}, {7047, 7050, U::Narrow, kUnattended}, {7050, 7053, U::AllDigital, kUnattended},
          {7053, 7060, U::AllDigital}, {7060, 7100, U::All}, {7100, 7130, U::All}, {7130, 7175, U::All}, {7175, 7200, U::All, kDx}},
         {{7030, A::QrpCw}, {7070, A::DigitalVoice}, {7090, A::QrpVoice}, {7110, A::Emergency}, {7165, A::Images}}},
        {1, "30m", {{10100, 10130, U::Cw}, {10130, 10150, U::Narrow}}, {{10116, A::QrpCw}}},
        {1, "20m",
         {{14000, 14060, U::Cw}, {14060, 14070, U::Cw}, {14070, 14089, U::Narrow}, {14089, 14099, U::Narrow, kUnattended},
          {14099, 14101, U::Beacons}, {14101, 14112, U::AllDigital, kUnattended}, {14112, 14125, U::All}, {14125, 14300, U::All},
          {14300, 14350, U::All}},
         {{14055, A::SlowCw}, {14060, A::QrpCw}, {14130, A::DigitalVoice}, {14195, A::Dxpeditions}, {14230, A::Images}, {14285, A::QrpVoice},
          {14300, A::Emergency}}},
        {1, "17m",
         {{18068, 18095, U::Cw}, {18095, 18105, U::Narrow}, {18105, 18109, U::Narrow, kUnattended}, {18109, 18111, U::Beacons},
          {18111, 18120, U::AllDigital, kUnattended}, {18120, 18168, U::All}},
         {{18086, A::QrpCw}, {18130, A::QrpVoice}, {18150, A::DigitalVoice}, {18160, A::Emergency}}},
        {1, "15m",
         {{21000, 21070, U::Cw}, {21070, 21090, U::Narrow}, {21090, 21110, U::Narrow, kUnattended}, {21110, 21120, U::Digital, kUnattended},
          {21120, 21149, U::Narrow}, {21149, 21151, U::Beacons}, {21151, 21450, U::All}},
         {{21055, A::SlowCw}, {21060, A::Qrp}, {21180, A::DigitalVoice}, {21285, A::QrpVoice}, {21340, A::Images}, {21360, A::Emergency}}},
        {1, "12m",
         {{24890, 24915, U::Cw}, {24915, 24925, U::Narrow}, {24925, 24929, U::Narrow, kUnattended}, {24929, 24931, U::Beacons},
          {24931, 24940, U::AllDigital, kUnattended}, {24940, 24990, U::All}},
         {{24906, A::QrpCw}, {24950, A::QrpVoice}, {24960, A::DigitalVoice}}},
        {1, "10m",
         {{28000, 28070, U::Cw}, {28070, 28120, U::Narrow}, {28120, 28150, U::Narrow, kUnattended}, {28150, 28190, U::Narrow},
          {28190, 28199, U::Beacons}, {28199, 28201, U::Beacons}, {28201, 28225, U::Beacons}, {28225, 28300, U::All, kWithBeacons},
          {28300, 28320, U::AllDigital, kUnattended}, {28320, 29000, U::All}, {29000, 29100, U::All}, {29100, 29200, U::Fm},
          {29200, 29300, U::AllDigital, kUnattended}, {29300, 29510, U::Satellites}, {29510, 29520, U::Guard}, {29520, 29590, U::FmRepeaters},
          {29620, 29700, U::FmRepeaters}},
         {{28055, A::SlowCw}, {28060, A::Qrp}, {28330, A::DigitalVoice}, {28360, A::QrpVoice}, {28680, A::Images}, {29600, A::FmCalling}}},

        {2, "160m",
         {{1800, 1810, U::Narrow}, {1810, 1830, U::Cw}, {1830, 1839, U::Cw, kDx}, {1839, 1840, U::Narrow, kDx | kUnattended},
          {1840, 1843, U::All, kDx}, {1843, 1850, U::Voice, kDx}, {1850, 2000, U::All}},
         {{1812, A::QrpCw}, {1910, A::QrpVoice}}},
        {2, "80m",
         {{3500, 3510, U::Cw, kDx}, {3510, 3560, U::Cw}, {3560, 3570, U::Cw}, {3570, 3580, U::Narrow}, {3580, 3590, U::Narrow},
          {3590, 3600, U::Narrow, kUnattended}, {3600, 3625, U::All, kUnattended}, {3600, 3650, U::All}, {3650, 3700, U::All},
          {3700, 3775, U::All}, {3775, 3800, U::All, kDx}, {3800, 3875, U::All}, {3875, 3900, U::All}, {3900, 4000, U::All}},
         {{3555, A::SlowCw}, {3560, A::QrpCw}, {3690, A::QrpVoice}, {3735, A::Images}, {3750, A::Emergency}, {3845, A::Images}, {3885, A::Am},
          {3985, A::Emergency}}},
        {2, "60m", {{5351.5, 5354, U::Narrow}, {5354, 5366, U::All}, {5366, 5366.5, U::WeakSignal, kUnattended}}, {}},
        {2, "40m",
         {{7000, 7025, U::Cw, kDx}, {7025, 7040, U::Cw}, {7040, 7047, U::Narrow}, {7047, 7050, U::Narrow, kUnattended},
          {7050, 7053, U::All, kUnattended}, {7053, 7060, U::All}, {7060, 7100, U::All}, {7100, 7130, U::All}, {7130, 7200, U::All},
          {7200, 7300, U::All}},
         {{7030, A::Qrp}, {7060, A::Emergency}, {7070, A::DigitalVoice}, {7090, A::QrpVoice}, {7165, A::Images}, {7240, A::Emergency},
          {7275, A::Emergency}, {7285, A::QrpVoice}, {7290, A::Am}}},
        {2, "30m", {{10100, 10130, U::Cw}, {10130, 10140, U::Narrow, kUnattended}, {10140, 10150, U::Digital}}, {{10116, A::QrpCw}}},
        {2, "20m",
         {{14000, 14025, U::Cw, kDx}, {14025, 14060, U::Cw}, {14060, 14070, U::Cw}, {14070, 14089, U::Narrow}, {14089, 14099, U::Narrow, kUnattended},
          {14099, 14101, U::Beacons}, {14101, 14112, U::All, kUnattended}, {14112, 14190, U::All}, {14190, 14200, U::All, kDx},
          {14200, 14285, U::All}, {14285, 14300, U::All}, {14300, 14350, U::All}},
         {{14055, A::SlowCw}, {14060, A::QrpCw}, {14230, A::Images}, {14285, A::QrpVoice}, {14285, A::Am}, {14300, A::Emergency}}},
        {2, "17m",
         {{18068, 18095, U::Cw}, {18095, 18105, U::Narrow}, {18105, 18109, U::Narrow, kUnattended}, {18109, 18111, U::Beacons},
          {18111, 18120, U::All, kUnattended}, {18120, 18168, U::All}},
         {{18086, A::QrpCw}, {18130, A::Qrp}, {18160, A::Emergency}}},
        {2, "15m",
         {{21000, 21070, U::Cw}, {21070, 21090, U::Narrow}, {21090, 21110, U::Narrow, kUnattended}, {21110, 21120, U::Digital, kUnattended},
          {21120, 21149, U::Narrow}, {21149, 21151, U::Beacons}, {21151, 21380, U::All}, {21380, 21450, U::All}},
         {{21060, A::QrpCw}, {21285, A::QrpVoice}, {21340, A::Images}, {21360, A::Emergency}}},
        {2, "12m",
         {{24890, 24915, U::Cw}, {24915, 24925, U::Narrow}, {24925, 24929, U::Narrow, kUnattended}, {24929, 24931, U::Beacons},
          {24931, 24940, U::All, kUnattended}, {24940, 24990, U::All}},
         {{24906, A::QrpCw}, {24950, A::QrpVoice}}},
        {2, "10m",
         {{28000, 28070, U::Cw}, {28070, 28120, U::Narrow}, {28120, 28150, U::Narrow, kUnattended}, {28150, 28190, U::Narrow},
          {28190, 28225, U::Beacons}, {28225, 28300, U::All, kWithBeacons},
          {28300, 28320, U::All, kUnattended}, {28320, 29000, U::All}, {29000, 29200, U::All}, {29200, 29300, U::All, kUnattended},
          {29300, 29510, U::Satellites}, {29510, 29520, U::Guard}, {29520, 29590, U::FmRepeaters},
          {29590, 29620, U::Fm}, {29620, 29700, U::FmRepeaters}},
         {{28055, A::SlowCw}, {28060, A::QrpCw}, {28330, A::DigitalVoice}, {28360, A::QrpVoice}, {28680, A::Images}, {29600, A::FmCalling}}},

        {3, "160m",
         {{1800, 1830, U::Cw}, {1830, 1840, U::Narrow}, {1840, 2000, U::All}},
         {{1836, A::Qrp}, {1836.6, A::Wspr}, {1840, A::Ft8}}},
        {3, "80m",
         {{3500, 3510, U::Cw, kDx}, {3510, 3535, U::Cw}, {3535, 3600, U::All}, {3600, 3775, U::All}, {3775, 3800, U::Voice, kDx},
          {3800, 3900, U::All}},
         {{3560, A::Qrp}, {3568.6, A::Wspr}, {3573, A::Ft8}, {3600, A::Emergency}, {3690, A::DigitalVoice}, {3690, A::QrpVoice}, {3735, A::Images},
          {3795, A::DxVoice}, {3845, A::Images}}},
        {3, "60m", {{5351.5, 5354, U::Narrow}, {5354, 5366, U::All}, {5366, 5366.5, U::WeakSignal}}, {}},
        {3, "40m",
         {{7000, 7030, U::Cw}, {7030, 7040, U::All}, {7040, 7060, U::All}, {7060, 7100, U::All}, {7100, 7200, U::All}},
         {{7030, A::Qrp}, {7038.6, A::Wspr}, {7040, A::RttyDx}, {7070, A::DigitalVoice}, {7074, A::Ft8}, {7090, A::QrpVoice}, {7095, A::DxVoice},
          {7110, A::Emergency}, {7165, A::Images}}},
        {3, "30m", {{10110, 10130, U::Cw}, {10130, 10150, U::Narrow}}, {{10116, A::Qrp}, {10136, A::Ft8}, {10138.6, A::Wspr}}},
        {3, "20m",
         {{14000, 14070, U::Cw}, {14070, 14110, U::Narrow}, {14100, 14112, U::All}, {14112, 14250, U::Voice}, {14250, 14350, U::Voice}},
         {{14055, A::SlowCw}, {14060, A::Qrp}, {14074, A::Ft8}, {14095.6, A::Wspr}, {14130, A::DigitalVoice}, {14195, A::DxVoice}, {14230, A::Images},
          {14285, A::QrpVoice}, {14300, A::Emergency}}},
        {3, "17m",
         {{18068, 18095, U::Cw}, {18095, 18110, U::Digital}, {18110, 18120, U::All}, {18120, 18168, U::Voice}},
         {{18086, A::Qrp}, {18100, A::Ft8}, {18104.6, A::Wspr}, {18130, A::QrpVoice}, {18160, A::DigitalVoice}, {18160, A::Emergency}}},
        {3, "15m",
         {{21000, 21070, U::Cw}, {21070, 21110, U::Narrow}, {21110, 21125, U::Digital}, {21125, 21150, U::Digital}, {21150, 21450, U::Voice}},
         {{21055, A::SlowCw}, {21060, A::Qrp}, {21074, A::Ft8}, {21094.6, A::Wspr}, {21180, A::DigitalVoice}, {21295, A::DxVoice}, {21340, A::Images},
          {21360, A::Emergency}}},
        {3, "12m",
         {{24890, 24915, U::Cw}, {24915, 24930, U::Narrow}, {24930, 24940, U::All, kDx}, {24940, 24990, U::Voice}},
         {{24906, A::Qrp}, {24915, A::Ft8}, {24924.6, A::Wspr}, {24950, A::QrpVoice}}},
        {3, "10m",
         {{28000, 28070, U::Cw}, {28070, 28150, U::Narrow}, {28150, 28190, U::Narrow, kDx}, {28190, 28201, U::Beacons}, {28201, 28225, U::Beacons},
          {28225, 29100, U::All}, {29100, 29300, U::All}, {29300, 29510, U::Satellites}, {29510, 29590, U::FmRepeaters}, {29520, 29620, U::Fm},
          {29620, 29700, U::FmRepeaters}},
         {{28055, A::SlowCw}, {28074, A::Ft8}, {28124.6, A::Wspr}, {28330, A::DigitalVoice}, {28360, A::Qrp}, {28495, A::Dx}, {28680, A::Images},
          {29600, A::FmCalling}}},
    };
    return all;
}

const BandPlan *bandPlan(int region, std::string_view band) {
    for (const BandPlan &p : bandPlans())
        if (p.region == region && equalsNoCase(p.band, band)) return &p;
    return nullptr;
}

std::vector<Segment> planLines(const BandPlan &plan, bool brief) {
    std::vector<Segment> out;
    for (Segment s : plan.segments) {
        if (brief) s.flags = 0;
        if (!out.empty() && s.lo < out.back().hi) s.lo = out.back().hi;
        if (s.lo >= s.hi) continue;
        if (!out.empty() && out.back().hi == s.lo && out.back().use == s.use && out.back().flags == s.flags) out.back().hi = s.hi;
        else out.push_back(s);
    }
    return out;
}

}  // namespace adif::reference
