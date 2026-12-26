// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The logged QSOs chosen in the Log Table: see ChosenQso.h. Its parts: the choice, let go when New QSO gets a new contact or
// another log comes to the front; where a logged QSO's contact and station were; what QSO Details shows of one; Edit in QSO Panel.
#import "Services/ChosenQso.h"

#import "Foundation/L10n.h"
#import "Foundation/MainThread.h"
#import "Foundation/Observe.h"
#import "Foundation/PluginHost.h"
#import "Services/Country.h"
#import "Services/Opportunities.h"
#import "Services/PotaParks.h"
#include "adif_enrich.h"
#include "adif_geo.h"
#include "adif_parks.h"
#include "adif_settings.h"
#include "adif_world.h"

#include <algorithm>
#include <cctype>
#include <cmath>

NSString *const ADIFChosenQsoChangedNotification = @"ADIFChosenQsoChanged";

namespace {

std::vector<adif::Record> gChosen;
// New QSO's fields as last seen, its date and times left out (they follow the clock): another contact lets the choice go.
std::vector<std::pair<std::string, std::string>> gContact;
intptr_t gBuffer = 0;  // the log the choice was made in
void (^gEditHandler)(const adif::Record &) = nil;
void (^gShowOnMapHandler)(int) = nil;

void posted() { [NSNotificationCenter.defaultCenter postNotificationName:ADIFChosenQsoChangedNotification object:nil]; }

std::vector<std::pair<std::string, std::string>> contactNow() {
    std::vector<std::pair<std::string, std::string>> out;
    for (const auto &f : currentqso::fields())
        if (f.first != "QSO_DATE" && f.first != "TIME_ON" && f.first != "TIME_OFF" && f.first != "QSO_DATE_OFF") out.push_back(f);
    return out;
}

bool same(const std::vector<adif::Record> &a, const std::vector<adif::Record> &b) {
    if (a.size() != b.size()) return false;
    for (size_t i = 0; i < a.size(); ++i)
        if (a[i].number != b[i].number || a[i].fields != b[i].fields) return false;
    return true;
}

// Watching New QSO and the log in front, once.
void watch() {
    static bool watching = false;
    if (watching) return;
    watching = true;
    gContact = contactNow();
    ui::observe(ADIFCurrentQsoChangedNotification, nil, nil, ^(NSNotification *note) {
        if (currentqso::partOf(note) != currentqso::Part::Fields) return;
        std::vector<std::pair<std::string, std::string>> now = contactNow();
        if (now == gContact) return;
        gContact = now;
        chosenqso::clear();
    });
    ui::observe(ADIFDocumentChangedNotification, nil, nil, ^(NSNotification *) {
        if (!gChosen.empty() && adifhost::buffer() != gBuffer) chosenqso::clear();
    });
}

std::string upper(std::string s) {
    for (char &c : s) c = (char)std::toupper((unsigned char)c);
    return s;
}

// The log's QSOs, worked out again only when it changes (as QSO Details does for New QSO's contact).
const std::vector<adif::MapQso> &logQsos() {
    static intptr_t buffer = 0;
    static uint64_t edit = UINT64_MAX;
    static std::vector<adif::MapQso> qsos;
    try {
        NppHandle h = adifhost::scintilla();
        if (buffer != adifhost::buffer() || edit != adifhost::editCount()) {
            adif::MapContext context;
            context.countries = &ADIFCountries();
            context.parks = &ADIFPotaParks();
            qsos = adif::mapData(adifhost::text(h), adifhost::lint(h).model, adif::MapFilter(), context).qsos;
            buffer = adifhost::buffer(), edit = adifhost::editCount();
        }
    } catch (...) {
    }
    return qsos;
}

}  // namespace

namespace chosenqso {

const std::vector<adif::Record> &chosen() { return gChosen; }

void choose(const std::vector<adif::Record> &records) {
    ADIF_ASSERT_MAIN("the QSOs chosen in the Log Table");
    watch();
    if (records.empty()) return clear();
    gBuffer = adifhost::buffer();
    if (same(records, gChosen)) return;
    gChosen = records;
    posted();
}

void clear() {
    if (gChosen.empty()) return;
    gChosen.clear();
    posted();
}

adif::ContactPlace placeOf(const adif::Record &r) {
    adif::ContactKnown known;
    known.fields = r.fields;
    known.parks = &ADIFPotaParks(), known.countries = &ADIFCountries();
    return adif::contactPlace(known);
}

bool homeOf(const adif::Record &r, double *lat, double *lon) {
    return (adif::locationToDegrees(r.get("MY_LAT"), true, lat) && adif::locationToDegrees(r.get("MY_LON"), false, lon)) ||
           adif::gridToLatLon(r.get("MY_GRIDSQUARE"), lat, lon) || adif::gridToLatLon(settings::stationGrid.get(), lat, lon) ||
           adif::gridToLatLon(opportunities::stationHome(), lat, lon);
}

std::string heading() {
    if (gChosen.empty()) return "";
    const adif::Record &r = gChosen[0];
    std::string when = adif::displayDate(r.get("QSO_DATE")), time = adif::displayTime(r.get("TIME_ON"));
    if (!time.empty()) when += (when.empty() ? "" : " ") + time;
    std::string text = trf("Logged QSO #{n}: {call}, {when}", {{"n", std::to_string(r.number)}, {"call", upper(r.get("CALL"))}, {"when", when}});
    if (gChosen.size() > 1) text += ", " + trf("and {n} more", {{"n", std::to_string(gChosen.size() - 1)}});
    return text;
}

currentqso::Details details() {
    currentqso::Details d;
    if (gChosen.empty()) return d;
    const adif::Record &r = gChosen[0];
    d.call = upper(r.get("CALL"));
    d.who = r.get("NAME");
    std::string country = r.get("COUNTRY");
    adif::CountryInfo entity;
    if (country.empty() && !ADIFCountries().empty() && ADIFCountries().lookup(d.call, &entity)) country = entity.name;
    for (const std::string &part : {r.get("QTH"), r.get("STATE"), country})
        if (!part.empty()) d.where += (d.where.empty() ? "" : " \u00B7 ") + part;

    // What the log says of it: its grid, how far and which way from where you were, its park, its confirmations.
    if (!r.get("GRIDSQUARE").empty()) d.facts.push_back({tr("Grid"), r.get("GRIDSQUARE")});
    const adif::ContactPlace place = placeOf(r);
    double hlat = 0, hlon = 0;
    if (place && !place.approximate && homeOf(r, &hlat, &hlon)) {
        double km = adif::greatCircleKm(hlat, hlon, place.lat, place.lon);
        long bearing = std::lround(adif::initialBearing(hlat, hlon, place.lat, place.lon)) % 360;
        d.facts.push_back({tr("Distance"), trf("{distance} at {bearing}°", {{"distance", adif::distanceText(km, settings::mapListUnits.get() == "mi")},
                                                                         {"bearing", std::to_string(bearing)}})});
    }
    std::string park = r.get("POTA_REF");
    if (park.empty()) park = r.get("SIG_INFO");
    if (!park.empty()) d.facts.push_back({tr("Park"), park});
    std::string confirmed;
    auto yes = [&](const char *field) { const std::string &v = r.get(field); return v == "Y" || v == "V" || v == "y" || v == "v"; };
    auto by = [&](const std::string &name) { confirmed += (confirmed.empty() ? "" : ", ") + name; };
    if (yes("LOTW_QSL_RCVD")) by("LoTW");
    if (yes("QSL_RCVD")) by(tr("QSL card"));
    if (yes("EQSL_QSL_RCVD")) by("eQSL");
    d.facts.push_back({tr("Confirmed"), confirmed.empty() ? tr("Not yet") : confirmed});
    if (!r.get("COMMENT").empty()) d.facts.push_back({tr("Comment"), r.get("COMMENT")});

    // The QSO as logged.
    std::string when = adif::displayDate(r.get("QSO_DATE")), time = adif::displayTime(r.get("TIME_ON"));
    std::string mode = r.get("SUBMODE").empty() ? r.get("MODE") : r.get("SUBMODE"), freq = r.get("FREQ");
    for (const std::string &part : {when + (time.empty() ? "" : " " + time), r.get("BAND"), freq.empty() ? std::string() : freq + " MHz", mode})
        if (!part.empty() && part != " ") d.qso += (d.qso.empty() ? "" : " \u00B7 ") + part;
    std::string rstS = r.get("RST_SENT"), rstR = r.get("RST_RCVD");
    if (!rstS.empty() || !rstR.empty())
        d.qso += (d.qso.empty() ? "" : " \u00B7 ") +
                 trf("{sent} sent, {rcvd} received", {{"sent", rstS.empty() ? "-" : rstS}, {"rcvd", rstR.empty() ? "-" : rstR}});

    // Your QSOs with the call, newest first.
    std::string key = adif::lookupCall(d.call);
    std::vector<const adif::MapQso *> mine;
    for (const adif::MapQso &q : logQsos())
        if (adif::lookupCall(q.call) == key) mine.push_back(&q);
    std::stable_sort(mine.begin(), mine.end(), [](const adif::MapQso *a, const adif::MapQso *b) { return a->date8 + a->time > b->date8 + b->time; });
    for (size_t i = 0; i < mine.size() && i < 6; ++i)
        d.history.push_back(mine[i]->date + "  " + mine[i]->time + "  " + mine[i]->band + "  " + mine[i]->mode +
                            (mine[i]->confirmed ? "  \u2713" : ""));
    if (mine.size() > 6) d.history.push_back(trf("and {n} more", {{"n", std::to_string(mine.size() - 6)}}));
    return d;
}

void edit(const adif::Record &record) {
    if (gEditHandler) gEditHandler(record);
}

void setEditHandler(void (^handler)(const adif::Record &record)) { gEditHandler = [handler copy]; }

void showOnMap(int record) {
    if (gShowOnMapHandler) gShowOnMapHandler(record);
}

void setShowOnMapHandler(void (^handler)(int record)) { gShowOnMapHandler = [handler copy]; }

}  // namespace chosenqso
