// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// Operating Aids' blocks, filled: see AidsInternal.h. Its parts: what Now, Send next, Before, You might and Reference say for the
// contact in New QSO, then the blocks put together (aidsContents), or only followed while the panel is hidden (aidsFollow).
//
// Decides:  nothing about which blocks show or how much of each: the core does (aids::plan), and which step is open (scripts::Steps).
// Facts:    only what the plugin knows: the running contest, the activation's count, the Map's opportunities, this log. A contest's
//           multipliers aren't known to it, so Now doesn't say what is new in one.
// See:      AidsPanel.mm (the panel, its presses and its menu), UI/AidsView.h (how the lines look).
#import "Panels/Qso/AidsInternal.h"

#import <Cocoa/Cocoa.h>

#import "Foundation/L10n.h"
#import "Foundation/Network.h"
#import "Foundation/PluginHost.h"
#import "Foundation/Strings.h"
#import "Services/AidScripts.h"
#import "Services/Country.h"
#import "Services/Hunt.h"
#import "Services/Opportunities.h"
#import "Services/RunningContest.h"
#import "Services/Satellites.h"
#import "Services/Spots.h"
#import "Services/Station.h"
#include "Scintilla.h"
#include "adif_aids.h"
#include "adif_contest.h"
#include "adif_edit.h"
#include "adif_geo.h"
#include "adif_reference.h"
#include "adif_satcoach.h"
#include "adif_scripts.h"
#include "adif_tools.h"

#include <cstdio>
#include <optional>
#include <string>
#include <utility>
#include <vector>

namespace aidspanel {

using Rows = std::vector<ADIFAidRow>;
namespace ref = adif::reference;

static const char *const kBetween = "  ·  ";

// A block's lines as they are filled, each with what it stands for when it is pressed.
struct Filled {
    Rows rows;
    std::vector<AidsLine> lines;
    ADIFAidRow &add(ADIFAidRow row, AidsLine line = {}) {
        lines.push_back(line);
        rows.push_back(std::move(row));
        return rows.back();
    }
};

static ADIFAidRow fact(std::string text, int severity, NSString *symbol) {
    ADIFAidRow r;
    r.text = std::move(text), r.severity = severity, r.symbol = symbol;
    return r;
}

#pragma mark - Now

// Activating while a contest runs: a duplicate or not under its rule; what of its exchange is wrong, still to copy, from the lookup or
// copied; which contest.
static Rows contestFacts(const std::string &call) {
    Rows out;
    const adif::ContestSetup cs = runningcontest::setup();
    if (!call.empty()) {
        const adif::i18n::Args args = {{"call", call}, {"rule", adif::dupeRuleText(cs)}};
        out.push_back(gQsoState.duplicate ? fact(trf("A duplicate: {call} is in the log ({rule})", args), 2, @"exclamationmark.triangle")
                                          : fact(trf("Not a duplicate ({rule})", args), 0, @"checkmark.circle"));
    }
    std::string asked, needed, copied, guessed;  // guessed: filled by the call lookup, so not heard yet
    auto add = [](std::string &to, const std::string &word) { to += (to.empty() ? "" : ", ") + word; };
    for (const std::string &field : adif::contestRows(cs)) {
        const std::string value = qsoValue(field.c_str());
        add(asked, field);
        if (value.empty()) {
            add(needed, field);
            continue;
        }
        const auto filled = gNewQso.lookup.filled.find(field);
        const bool looked = filled != gNewQso.lookup.filled.end() && filled->second == value;
        if (std::string wrong = adif::contestRowProblem(cs, field, value); !wrong.empty()) out.push_back(fact(wrong, 1, @"exclamationmark.circle"));
        else add(looked ? guessed : copied, field + " " + value);
    }
    if (call.empty() && !asked.empty()) out.push_back(fact(trf("Copy their exchange: {fields}", {{"fields", asked}}), 0, @"arrow.down.circle"));
    else {
        if (!needed.empty()) out.push_back(fact(trf("Still to copy: {fields}", {{"fields", needed}}), 0, @"arrow.down.circle"));
        if (!guessed.empty()) out.push_back(fact(trf("From the lookup, so listen for it: {fields}", {{"fields", guessed}}), 0, @"ear"));
        if (needed.empty() && !copied.empty()) out.push_back(fact(trf("Copied: {fields}", {{"fields", copied}}), 0, @"checkmark.circle"));
    }
    out.push_back(fact(runningcontest::label(), 0, @"flag.checkered"));
    return out;
}

// The activation's count: read from the whole log, so again only when the log, the activation, your call, the day or the language
// changes.
static const std::vector<station::ActivationProgress> &activationNow(NppHandle h) {
    static adifhost::Version read;
    static std::string readFor;
    static std::vector<station::ActivationProgress> counts;
    const station::Activation a = station::activation();
    std::string key = std::to_string(a.active) + " " + std::to_string((int)a.program) + " " + settings::stationCall.get() + " " +
                      adifhost::utcNow("%Y%m%d") + " " + adif::i18n::language();
    for (const std::string &r : a.refs) key += " " + r;
    if (adifhost::current(h, read) && key == readFor) return counts;
    counts = station::activationCounts(adifhost::text(h), adifhost::lint(h).model);
    read = adifhost::version(h), readFor = key;
    return counts;
}

// Activating: the activation's count, then the station's state (aids::activatingCues).
static Rows activatingFacts(NppHandle h, const std::string &call) {
    aidsSync(h);
    aids::ActivatingState s;
    for (const station::ActivationProgress &p : activationNow(h)) s.activation.push_back({p.text, p.qsos, p.needed});
    s.callEntered = !call.empty();
    s.duplicate = gQsoState.duplicate;
    s.missing = gQsoState.missing;
    s.saved = !adifhost::sci(h, SCI_GETMODIFY);
    s.offline = ADIFOffline();
    s.services = gAids.services;
    s.waiting = gAids.waiting;
    s.spots = spotfeeds::wanted() && ADIFSlowNetwork();
    static NSString *const kSymbols[] = {@"flag.checkered", @"checkmark.circle", @"doc.on.doc", @"internaldrive",
                                         @"arrow.triangle.2.circlepath", @"wifi.slash", @"antenna.radiowaves.left.and.right"};
    Rows out;
    for (const aids::Cue &c : aids::activatingCues(s)) {
        out.push_back(fact(c.text, c.severity, kSymbols[c.kind]));
        out.back().count = c.count, out.back().needed = c.needed;
    }
    return out;
}

// Hunting: where the call stands among the opportunities, the spot's frequency or mode when the form's is another, what Next chooses
// (the Map's, adif_chase.h).
static Rows huntingFacts(const std::string &call) {
    Rows out;
    if (gQsoState.duplicate && !call.empty())
        out.push_back(fact(trf("A duplicate: {call} is in the log today on this band and mode", {{"call", call}}), 2, @"exclamationmark.triangle"));
    if (settings::aidsOpportunities.get())
        for (const opportunities::ChaseLine &l : opportunities::chaseLines(call, qsoValue("FREQ"), qsoValue("MODE"))) {
            out.push_back(fact(l.text, l.severity, ADIFString(l.symbol)));
            out.back().next = l.next;
        }
    return out;
}

// Satellite: the one in hand as things are now (adif_satcoach.h), and the fields of a QSO by it. Its passes are worked out again only
// when the satellite, its elements or your grid change, or the pass has ended.
static adif::sat::Coaching satelliteCoaching(const std::string &grid) {
    static adif::sat::Pass pass;
    static bool any = false;
    static std::string passFor;
    static double passAt = 0;
    gAids.satelliteFields.clear();
    satellites::readKept();
    const std::string name = aidsSatellite(), mode = qsoValue("MODE");
    adif::sat::Coaching out;
    if (name.empty()) {
        out.facts.push_back(tr("Which satellite? Choose one on the Map, or fill SAT_NAME"));
        return out;
    }
    const satellites::Satellite *s = satellites::named(name);
    adif::sat::InHand in;
    in.name = s ? s->name : name, in.mode = mode;
    in.now = adif::sat::julianOfUnix([[NSDate date] timeIntervalSince1970]);
    in.home = !grid.empty() && adif::gridToLatLon(grid, &in.station.lat, &in.station.lon);
    if (s) {
        in.orbit = &s->orbit;
        if (satellites::transmittersKnown()) in.transmitters = &s->transmitters;
    }
    if (s && in.home) {
        const std::string key = std::to_string(s->elements.catalog) + " " + std::to_string(s->elements.epochJd) + " " + grid;
        if (key != passFor || (any && pass.set > 0 && pass.set <= in.now) || in.now - passAt > 1.0 / 24 || in.now < passAt)
            any = adif::sat::passAt(s->orbit, in.station, in.now, &pass), passFor = key, passAt = in.now;
    }
    out = adif::sat::coach(in, s && in.home && any ? &pass : nullptr);
    if (s)
        if (const adif::sat::State state = satellites::stateOf(*s); state == adif::sat::State::Inactive || state == adif::sat::State::NotHeard ||
                                                                    state == adif::sat::State::Telemetry)
            out.facts.insert(out.facts.begin(), satellites::stateName(state) + ": " + satellites::stateReason(*s));
    if (!s && satellites::all().empty())
        out.steps = {tr("Its orbit and frequencies come with the Map's Satellites layer: tick it once, and they are kept on this Mac")};
    gAids.satelliteFields = adif::sat::qsoFields(in.name, in.transmitters ? adif::sat::transmitterFor(*in.transmitters, mode) : nullptr, mode);
    return out;
}

static Rows satelliteFacts(const adif::sat::Coaching &coaching, NppHandle h, const std::string &call) {
    Rows out;
    if (gQsoState.duplicate && !call.empty())
        out.push_back(fact(trf("A duplicate: {call} is in the log today on this band and mode", {{"call", call}}), 2, @"exclamationmark.triangle"));
    for (const std::string &f : coaching.facts) out.push_back(fact(f, 0, out.empty() ? @"antenna.radiowaves.left.and.right" : @"clock"));
    if (station::activation().active)
        for (const station::ActivationProgress &p : activationNow(h)) {
            out.push_back(fact(p.text, 0, @"flag.checkered"));
            out.back().count = p.qsos, out.back().needed = p.needed;
        }
    if (const std::string name = aidsSatellite(); !name.empty())
        if (const AidsSatelliteQsos &before = aidsSatelliteQsos(h, name); before.count)
            out.push_back(fact(trp("Your QSOs via {satellite}: {n} (last {date})", "Your QSOs via {satellite}: {n} (last {date})", (long long)before.count,
                                   {{"satellite", name}, {"date", before.last}}),
                               0, @"clock.arrow.circlepath"));
    return out;
}

// Send next for a satellite: how to work it, the step for now first where there isn't room for them all.
static Filled satelliteSteps(const adif::sat::Coaching &c, const aids::Placed &at) {
    Filled out;
    const bool all = at.items >= c.steps.size();
    for (size_t k = 0; k < at.items && k < c.steps.size(); ++k) {
        const size_t i = all ? k : (c.next + k) % c.steps.size();
        ADIFAidRow &r = out.add(fact(c.steps[i], 0, [NSString stringWithFormat:@"%zu.circle%@", i + 1, i == c.next ? @".fill" : @""]));
        r.most = at.size == aids::Size::OneLine ? 1 : 0;
        if (r.most) r.why = r.text;
    }
    return out;
}

// Log: the fields a QSO by the satellite needs, and Use in New QSO while New QSO hasn't them.
static Filled satelliteLog(const aids::Placed &at) {
    std::string text, yours;
    bool there = true;
    for (const auto &[name, value] : gAids.satelliteFields) {
        if (value.empty()) {
            if (name != "SAT_MODE") yours += (yours.empty() ? "" : ", ") + name;
            continue;
        }
        text += (text.empty() ? "" : kBetween) + name + " " + value;
        there &= qsoValue(name.c_str()) == value;
    }
    Filled out;
    ADIFAidRow &r = out.add(fact(text, 0, @"square.and.pencil"));
    r.use = !there;
    r.most = at.size == aids::Size::Full ? 0 : 1;
    if (!yours.empty()) {
        const std::string mine = trf("Yours to fill, where you were in its band: {fields}", {{"fields", yours}});
        if (at.size == aids::Size::Full) out.add(fact(mine, 0, @"pencil"));
        else r.why = text + "\n" + mine;
    } else if (r.most) r.why = text;
    return out;
}

static Rows factsFor(aids::Activity activity, NppHandle h, const std::string &call, const adif::sat::Coaching &coaching) {
    Rows found, out;
    switch (activity) {
        case aids::Activity::Everyday: break;  // none: Before leads
        case aids::Activity::Hunting: found = huntingFacts(call); break;
        case aids::Activity::Satellite: found = satelliteFacts(coaching, h, call); break;
        case aids::Activity::Activating: found = aidsContest() ? contestFacts(call) : activatingFacts(h, call); break;
    }
    std::vector<int> severities;
    for (const ADIFAidRow &r : found) severities.push_back(r.severity);
    for (size_t i : aids::factOrder(activity, severities)) out.push_back(std::move(found[i]));
    return out;
}

// Facts on one line together, each in its own colour; the line's tooltip has each on its own.
static ADIFAidRow together(const Rows &facts, size_t from, int most) {
    ADIFAidRow line = facts[from];
    line.text.clear(), line.count = line.needed = 0, line.most = most;
    for (size_t i = from; i < facts.size(); ++i) {
        line.text += (i > from ? kBetween : "") + facts[i].text;
        line.why += (i > from ? "\n" : "") + facts[i].text;
        line.pieces.push_back({facts[i].text, facts[i].severity});
        line.next |= facts[i].next;
    }
    return line;
}

// The facts in the room there is: the first as the banner, then each on a line; in a panel of middle height, the others together; in a
// short one, them all in one line.
static Rows nowRows(Rows facts, aids::Size size) {
    if (facts.empty()) return facts;
    if (size == aids::Size::OneLine) return {together(facts, 0, 1)};
    facts.front().kind = ADIFAidRow::Banner;
    if (size == aids::Size::Full) return facts;
    size_t own = 1;
    while (own < facts.size() && facts[own].needed) ++own;  // each park's count has its bar
    if (own == facts.size()) return facts;
    facts[own] = together(facts, own, 2);
    facts.resize(own + 1);
    return facts;
}

#pragma mark - Send next

// The scripts for the activity, the mode and the moment, written out, as the steps of this exchange. Why there are none, when there is
// a reason to say; "" otherwise.
static std::string makeSteps(aids::Activity activity, const std::string &call, const std::optional<sc::ModeGroup> &group,
                             const sc::Values &values) {
    gAids.scripts.clear();
    if (!adif::aids::sameContact(gAids.stepsCall, call)) gAids.stepsCall = call;
    std::vector<std::string> ids;
    if (group) {
        const std::vector<sc::Script> all = aidscripts::all();
        for (const sc::Script *s : sc::applicable(all, aids::activityBit(activity, aidsContest()), *group, call.empty())) {
            std::vector<std::string> missing;
            AidsStep step = {s->id, aidscripts::titleOf(*s), sc::fill(aidscripts::textOf(*s), values, &missing), ""};
            std::string names;
            for (const std::string &m : missing) names += (names.empty() ? "{" : ", {") + m + "}";
            if (!names.empty()) step.missing = trf("Not known yet: {variables} (New QSO, or the profile's Station Facts)", {{"variables", names}});
            ids.push_back(s->id);
            gAids.scripts.push_back(std::move(step));
        }
    }
    std::string exchange = std::to_string(aids::activityBit(activity, aidsContest())) + " " +
                           (group ? std::string(sc::modeGroupId(*group)) : "") + " " + gAids.stepsCall;
    gAids.steps.set(ids, exchange);
    if (group) return "";
    const std::string mode = qsoValue("MODE");
    return mode.empty() ? tr("Scripts follow New QSO's MODE, and none is set yet (the menu's Scripts can choose the mode)")
                        : trf("No scripts for {mode}: its program makes its own messages (the menu's Scripts can choose a mode)", {{"mode", mode}});
}

static Filled sendLines(const aids::Placed &at, const std::string &none, bool typed) {
    const int most = at.size == aids::Size::OneLine ? 1 : 0;
    Filled out;
    if (gAids.scripts.empty()) {
        ADIFAidRow &why = out.add(fact(none, 0, @"text.quote"));
        why.most = most;
        if (most) why.why = none;
    }
    for (size_t i : gAids.steps.shown(at.items)) {
        const AidsStep &s = gAids.scripts[i];
        ADIFAidRow r;
        r.kind = i == gAids.steps.open() ? ADIFAidRow::OpenStep : ADIFAidRow::Step;
        r.title = s.title, r.text = s.text, r.why = r.kind == ADIFAidRow::Step ? s.text : s.missing;
        r.step = i + 1, r.steps = gAids.scripts.size(), r.copied = gAids.steps.copied(i);
        r.typed = typed, r.most = most;
        out.add(std::move(r), {AidsLine::Step, i});
    }
    return out;
}

#pragma mark - Before

// Your QSOs with them in this log: how many and the last; under it, when there is room, the newest and what you noted.
static Filled beforeLines(const aids::Placed &at, const std::string &call) {
    Filled out;
    ADIFAidRow &first = out.add(gAids.earlier ? fact(trp("Before: {n} QSO with {call}, the last {last}",
                                                         "Before: {n} QSOs with {call}, the last {last}",
                                                         (long long)gAids.earlier, {{"call", call}, {"last", gAids.lastQso}}),
                                                     0, @"clock.arrow.circlepath")
                                              : fact(trf("First QSO with {call} in this log", {{"call", call}}), 0, @"sparkles"));
    const std::string &all = gAids.earlierNotes;
    const std::string notes = all.empty() ? "" : trf("Your notes then: {notes}", {{"notes", adif::shortened(all, 160)}});
    if (at.size != aids::Size::Full) {
        first.most = 1;
        first.why = first.text + (notes.empty() ? "" : "\n" + notes);
        return out;
    }
    for (size_t k = 0; k < gAids.history.size() && k < at.items; ++k) {
        const AidsEarlierQso &q = gAids.history[k];
        std::string line = q.when;
        auto part = [&](const std::string &p) {
            if (!p.empty()) line += kBetween + p;
        };
        part(q.band + (q.band.empty() || q.mode.empty() ? "" : " ") + q.mode);
        part(q.name + (q.name.empty() || q.qth.empty() ? "" : ", ") + q.qth);
        part(q.sent.empty() && q.rcvd.empty() ? "" : q.sent + "/" + q.rcvd);
        out.add(fact(line, 0, @"clock")).why = q.notes;
    }
    if (!notes.empty()) out.add(fact(notes, 0, @"note.text")).why = all;
    return out;
}

#pragma mark - You might

static aids::Context suggestionContext(aids::Activity activity, aids::Level level, const std::string &call,
                                       const std::optional<sc::ModeGroup> &group) {
    aids::Context c;
    c.activity = activity;
    c.contest = aidsContest();
    c.call = call;
    c.name = !qsoValue("NAME").empty();
    c.qth = !qsoValue("QTH").empty();
    c.report = !qsoValue("RST_SENT").empty() && !qsoValue("RST_RCVD").empty();
    c.notes = qsoValue("NOTES") + " " + qsoValue("COMMENT");
    c.earlierNotes = gAids.earlierNotes;
    c.earlier = gAids.earlier;
    c.dismissed = aidsDismissed();
    c.off = aidsTopicsOff(activity);
    for (const aids::Prompt &p : aids::library()) c.noteWords.push_back(*p.note ? tr(p.note) : std::string());
    c.level = level;
    c.modes = group ? sc::modeBit(*group) : 0;
    c.parkToPark = activity == aids::Activity::Activating && !c.contest && (hunt::current().ticks & adif::hunt::kParkToPark);
    return c;
}

static Filled mightLines() {
    const bool notes = !aidsNoteField().empty();
    Filled out;
    for (size_t i = 0; i < gAids.shown.size(); ++i) {
        const aids::Prompt &p = *gAids.shown[i].prompt;
        ADIFAidRow r;
        r.kind = ADIFAidRow::Suggestion;
        r.text = tr(p.text), r.why = gAids.shown[i].why;
        if (p.category == aids::Category::Practice) r.symbol = @"checkmark.seal";
        r.note = *p.note && notes;
        out.add(std::move(r), {AidsLine::Suggestion, i});
    }
    if (gAids.shown.empty()) out.add(fact(tr("No suggestions left: you have dismissed them all"), 0, nil)).kind = ADIFAidRow::Restore;
    return out;
}

#pragma mark - Reference

static ADIFAidRow part(std::string text, bool open) {
    ADIFAidRow r;
    r.kind = ADIFAidRow::Part, r.text = std::move(text), r.open = open;
    r.why = tr("Click to open it or close it");
    return r;
}
static ADIFAidRow entry(std::string first, std::string text) {
    ADIFAidRow r;
    r.kind = ADIFAidRow::Entry, r.title = std::move(first), r.text = std::move(text);
    return r;
}
static ADIFAidRow footnote(std::string text, std::string why) {
    ADIFAidRow r;
    r.kind = ADIFAidRow::Footnote, r.most = 0, r.text = std::move(text), r.why = std::move(why);
    return r;
}
// A frequency in MHz, as New QSO's FREQ has it: to the kilohertz, further when the plan goes further (7.0386).
static std::string megahertz(double khz) {
    char text[32];
    std::snprintf(text, sizeof text, "%.4f", khz / 1000);
    std::string out(text);
    if (out.back() == '0') out.pop_back();
    return out;
}
static std::string read(const ref::Source &s) {
    return trf("{title}, {date} (read {read}): {url}", {{"title", s.title}, {"date", s.dated}, {"read", s.read}, {"url", s.url}});
}

// The IARU's band plan for the band in New QSO, in the Region the station's call is in; or why there is none.
static void addBandPlan(Filled &out, bool full, const std::string &mycall) {
    std::string band = qsoValue("BAND");
    if (band.empty()) band = adif::bandForFrequency(qsoValue("FREQ"));
    adif::CountryInfo entity;
    const bool known = !mycall.empty() && !ADIFCountries().empty() && ADIFCountries().lookup(mycall, &entity);
    const int region = known ? ref::ituRegion(entity) : 0;
    const ref::BandPlan *plan = ref::bandPlan(region, band);
    out.add(part(plan ? trf("Band plan: {band}, IARU Region {region}", {{"band", plan->band}, {"region", std::to_string(region)}}) : tr("Band plan"),
                 gAids.bandPlanOpen),
            {AidsLine::BandPlan});
    if (!gAids.bandPlanOpen) return;
    if (!plan) {
        out.add(footnote(band.empty()    ? tr("No band in New QSO yet")
                         : mycall.empty() ? tr("Which plan depends on where your station is, and its callsign isn't set")
                         : !region        ? trf("Which plan depends on where your station is, and {call} doesn't say", {{"call", mycall}})
                                          : trf("No plan here for {band}: 160 to 10 metres only", {{"band", band}}),
                         ""));
        return;
    }
    for (const ref::Segment &s : ref::planLines(*plan, !full)) {
        std::string use = tr(ref::useText(s.use));
        if (s.flags & ref::kDx) use += "; " + tr("DX first");
        if (s.flags & ref::kUnattended) use += "; " + tr("unattended data stations");
        if (s.flags & ref::kWithBeacons) use += "; " + tr("beacons too");
        out.add(entry(megahertz(s.lo) + "–" + megahertz(s.hi), use));
    }
    if (full && !plan->centres.empty()) {
        std::string centres;
        for (const ref::Centre &c : plan->centres)
            centres += (centres.empty() ? "" : kBetween) + megahertz(c.khz) + " " + tr(ref::activityText(c.activity));
        out.add(footnote(trf("Centres of activity: {list}", {{"list", centres}}), ""));
    }
    const ref::Source &source = ref::bandPlanSource(region);
    out.add(footnote(trf("The IARU's recommendation, {date}. Your licence's limits come first.", {{"date", source.dated}}), read(source)));
}

static void addQCodes(Filled &out) {
    out.add(part(tr("Q-codes"), gAids.qCodesOpen), {AidsLine::QCodes});
    if (!gAids.qCodesOpen) return;
    for (const ref::QCode &q : ref::qCodes()) out.add(entry(q.code, tr(q.text)));
    out.add(footnote(tr("With a question mark, the same as a question. The codes the IARU lists for use on the air."),
                           read(ref::qCodesSource()) + "\n" + read(ref::qCodesMeaningSource())));
}

#pragma mark - The blocks

static void addBlock(ADIFAidsContents &to, aids::Block block, Filled lines, bool headed, const std::string &after = "", const std::string &why = "") {
    ADIFAidBlock b;
    b.id = std::string(aids::blockId(block));
    b.name = tr(aids::blockTitle(block));
    if (headed) b.heading = b.name + after, b.why = why;
    b.rows = std::move(lines.rows);
    gAids.lines.insert(gAids.lines.end(), lines.lines.begin(), lines.lines.end());
    to.blocks.push_back(std::move(b));
}

void aidsFollow(aids::Activity activity, aids::Moment moment) {
    if (gAids.hidden) return;
    const aids::Level level = aids::parseLevel(settings::aidsLevel.text(aids::activityKey(activity)));
    const std::string &call = gAids.call;
    aidsEarlier(adifhost::scintilla(), call);  // the suggestions weigh what earlier QSOs' notes say
    // gAids.shown stays as the hidden panel shows it, which its lines point into, until aidsContents makes it again.
    gAids.suggester.update(suggestionContext(activity, level, call, aidsModeGroup()),
                           aids::parseTiming(settings::aidsTiming.text(aids::activityKey(activity))), moment, false);
    if (!adif::aids::sameContact(gAids.stepsCall, call)) gAids.stepsCall = call;  // as makeSteps keeps it
}

ADIFAidsContents aidsContents(aids::Activity activity, aids::Height height, aids::Moment moment) {
    ADIFAidsContents out;
    gAids.lines.clear();
    if (gAids.hidden) {
        out.title = T(@"Operating Aids: hidden"), out.hidden = true;
        return out;
    }
    const aids::Level level = aids::parseLevel(settings::aidsLevel.text(aids::activityKey(activity)));
    out.title = T(@"Operating Aids");
    NppHandle h = adifhost::scintilla();
    const std::string &call = gAids.call;
    aidsEarlier(h, call);
    const std::optional<sc::ModeGroup> group = aidsModeGroup();
    const aids::Context context = suggestionContext(activity, level, call, group);
    // The suggestions for this contact, moved on when their timing says so. Seen only where they show: not counted alone, closed, or
    // off. Off stops the suggestions alone, every other block stays; they follow the contact meanwhile, so that on again they are its own.
    const bool seen = aidsPanelShown() && height == aids::Height::Tall && level != aids::Level::Off;
    gAids.shown = gAids.suggester.update(context, aids::parseTiming(settings::aidsTiming.text(aids::activityKey(activity))), moment, seen);

    const sc::Values values = scriptValues();
    const bool satellite = activity == aids::Activity::Satellite;
    const adif::sat::Coaching coaching = satellite ? satelliteCoaching(values.count("MYGRID") && !values.at("MYGRID").empty() ? values.at("MYGRID") : hunt::homeGrid()) : adif::sat::Coaching();
    Rows facts = factsFor(activity, h, call, coaching);
    const std::string none = makeSteps(activity, call, group, values);
    aids::Known known;
    known.activity = activity, known.height = height, known.contact = !call.empty();
    known.facts = facts.size();
    known.steps = satellite ? coaching.steps.size() : gAids.scripts.size(), known.noScripts = !satellite && !none.empty();
    known.log = satellite && !gAids.satelliteFields.empty();
    known.history = aidsHistoryCount(activity), known.earlier = gAids.earlier;
    known.suggestions = gAids.shown.size(), known.allDismissed = aids::allDismissed(context);
    known.reference = gAids.reference;
    const aids::Plan plan = aids::plan(known);

    out.compact = height == aids::Height::Short;
    const bool headed = height == aids::Height::Tall;  // a heading over each block, where there is room
    for (const aids::Placed &at : plan.blocks) {
        switch (at.block) {
            case aids::Block::Now: {
                Filled lines;
                for (ADIFAidRow &r : nowRows(std::move(facts), at.size)) lines.add(std::move(r));
                addBlock(out, at.block, std::move(lines), headed);
                break;
            }
            case aids::Block::Log: addBlock(out, at.block, satelliteLog(at), headed); break;
            case aids::Block::SendNext:
                if (satellite) {
                    addBlock(out, at.block, satelliteSteps(coaching, at), headed);
                    break;
                }
                addBlock(out, at.block, sendLines(at, none, group && *group != sc::ModeGroup::Phone), headed,
                         group ? " · " + tr(sc::modeGroupTitle(*group)) : "",
                         tr("Written out with New QSO's fields and your station's: a {VARIABLE} still showing has no value yet. "
                            "Control-click for which scripts show, or Edit Scripts."));
                break;
            case aids::Block::Before: addBlock(out, at.block, beforeLines(at, call), false); break;  // its first line says "Before"
            case aids::Block::YouMight: addBlock(out, at.block, mightLines(), headed); break;
            case aids::Block::Reference: {
                Filled lines;
                addBandPlan(lines, at.size == aids::Size::Full, values.count("MYCALL") ? values.at("MYCALL") : "");
                addQCodes(lines);
                addBlock(out, at.block, std::move(lines), headed);
                break;
            }
        }
    }
    if (plan.waiting) {  // the panel is too short for them
        out.waiting = TP(@"{n} suggestion waits", @"{n} suggestions wait", (long long)plan.waiting);
        std::string list = tr("The panel is too short to show them. Make it taller for:");
        for (const aids::Suggestion &s : gAids.shown) list += "\n• " + tr(s.prompt->text);
        out.waitingWhy = ADIFString(list);
    }
    return out;
}

}  // namespace aidspanel
