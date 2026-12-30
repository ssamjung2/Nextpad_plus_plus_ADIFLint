// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The sites with awards: see AwardSites.h. Its parts: the sites, their answers kept, asking each, and what the windows ask of it.
#import "Services/AwardSites.h"

#import "Foundation/L10n.h"
#import "Foundation/Network.h"
#import "Foundation/PluginHost.h"
#import "Foundation/Strings.h"
#import "Services/Country.h"
#import "Services/Integrations.h"
#import "Services/Lookup.h"

#include "adif_settings.h"

#include <map>
#include <memory>
#include <string_view>
#include <utility>

using adif::services::Award;
using namespace adifhost;

NSNotificationName const ADIFAwardSitesChangedNotification = @"ADIFAwardSitesChanged";

namespace awardsites {

namespace {

// The sites with awards, in the order shown. eQSL.cc's eAwards, HamAward's and HAMLOG's awards are not among them: each is
// shown only on its website, and none documents an interface for programs (eqsl.cc/QSLcard/Programming.cfm, hamaward.cloud
// and hamlog.online, read 2026-11-07, as docs/reference/awards.md's "Awards" says).
Site made(const char *id, const char *name, const char *note, const char *website) {
    Site s;
    s.id = id, s.name = name, s.note = note, s.website = website;
    return s;
}
Site sites[] = {
    made("clubsota", "ClubsOTA", N_("ClubsOTA's own awards: an independent club programme, not affiliated with Parks on the Air."),
         "https://clubsota.app/awards"),
    made("eqsl-info", "eQSL.info", N_("eQSL.info's own awards: not ARRL's, CQ's or eQSL.cc's."), "https://www.eqsl.info/awards"),
    made("lotw", "LoTW", N_("ARRL's DXCC awards, from the credits LoTW has granted to your DXCC record."),
         "https://lotw.arrl.org/"),
    made("pota", "POTA", N_("Parks on the Air's awards for Your Station's callsign: those earned, then the next tiers."),
         "https://pota.app/user/achievements/earned"),
    made("qrz-logbook", "QRZ.com", N_("QRZ.com's own awards, counted from the open log's QSOs that QRZ.com confirmed: an estimate."),
         "https://www.qrz.com/"),
};
static_assert(sizeof sites / sizeof sites[0] == kSites);

void changed() { [NSNotificationCenter.defaultCenter postNotificationName:ADIFAwardSitesChangedNotification object:nil]; }

// The answers on disk (an online site's last good one); QRZ.com's count is the open log's, made again each time.
std::string file() { return configDir() + "/award-sites.json"; }

void keep() {
    std::map<std::string, adif::services::AwardsAnswer> answers;
    for (const Site &s : sites)
        if (s.at > 0 && s.severity < 2 && !(&s == &sites[kQrz])) answers[s.id] = {s.at, s.who, s.message, s.severity, s.awards};
    const std::string json = adif::services::awardsAnswersJson(answers);
    [[NSData dataWithBytes:json.data() length:json.size()] writeToFile:ADIFString(file()) atomically:YES];  // not written: asked again
}

void restore() {
    static bool done = false;
    if (done) return;
    done = true;
    NSData *d = [NSData dataWithContentsOfFile:ADIFString(file())];
    if (!d) return;
    const auto answers = adif::services::parseAwardsAnswers(std::string_view((const char *)d.bytes, d.length));
    for (Site &s : sites)
        if (auto it = answers.find(s.id); it != answers.end())
            s.at = it->second.at, s.who = it->second.who, s.message = it->second.message, s.severity = it->second.severity, s.awards = it->second.awards;
}

void finish(Site &s, std::vector<Award> awards, std::string message, int severity) {
    adif::services::sortAwards(&awards);
    s.awards = std::move(awards);
    s.message = std::move(message);
    s.severity = s.message.empty() ? -1 : severity;
    s.loading = false;
    s.at = NSDate.date.timeIntervalSince1970;
    keep();
    changed();
}

void failed(Site &s, const std::string &message) {  // what it answered before goes on showing, under why it didn't now
    s.loading = false;
    s.message = message;
    s.severity = 2;
    changed();
}

std::string httpWhy(NSInteger status, NSString *error, const std::string &parsed) {
    if (error) return ADIFStd(error);
    if (!parsed.empty() && parsed.rfind("not a ", 0) != 0) return parsed;
    return "HTTP " + std::to_string(status);
}

// ClubsOTA: its definitions (public), then, with a token, the ones you earned.
void fetchClubsota() {
    Site &s = sites[kClubsota];
    unsigned run = ++s.run;
    s.loading = true;
    changed();
    ADIFClubsotaGet(@"/awards/definitions", NO, ^(NSInteger status, NSString *body, NSString *error) {
        if (run != s.run) return;
        std::string why;
        std::vector<Award> defs;
        if (!error && status == 200) defs = adif::services::parseClubsotaAwardDefinitions(ADIFStd(body), &why);
        if (defs.empty()) return failed(s, trf("ClubsOTA's awards didn't come: {why}", {{"why", httpWhy(status, error, why)}}));
        if (!integrations::usableUser("clubsota"))
            return finish(s, std::move(defs),
                          tr("To see which you have earned, add a ClubsOTA token with the awards:read and profile:read scopes in Settings."), 1);
        auto kept = std::make_shared<std::vector<Award>>(std::move(defs));
        ADIFClubsotaGet(@"/me/awards", YES, ^(NSInteger st, NSString *mine, NSString *err) {
            if (run != s.run) return;
            std::string why2, msg;
            int sev = -1;
            if (err || st != 200) {
                adif::services::ClubsotaReply r = adif::services::parseClubsotaReply(ADIFStd(mine));
                msg = st == 401   ? tr("ClubsOTA didn't accept the token: it is wrong, expired or revoked.")
                      : st == 403 ? tr("The ClubsOTA token lacks the awards:read and profile:read scopes the awards you earned need.")
                                  : trf("The awards you earned didn't come: {why}", {{"why", httpWhy(st, err, r.error)}});
                sev = st == 403 ? 1 : 2;
            } else if (adif::services::applyClubsotaEarned(ADIFStd(mine), kept.get(), &why2) < 0) {
                msg = trf("The awards you earned didn't come: {why}", {{"why", why2}});
                sev = 2;
            }
            finish(s, std::move(*kept), msg, sev);
        });
    });
}

// An eQSL.info refusal, in words.
std::string eqslInfoWhy(NSInteger status, NSString *error, NSString *body, const char *scope) {
    if (error) return ADIFStd(error);
    if (status == 401) return tr("eQSL.info didn't accept the key: it is wrong or revoked.");
    if (status == 403) return trf("the key lacks the {scope} scope", {{"scope", scope}});
    if (status == 429) return tr("too many requests (it takes 120 a minute); Refresh in a minute");
    adif::services::EqslInfoReply e = adif::services::parseEqslInfoReply(ADIFStd(body));
    return httpWhy(status, nil, e.message);
}

// eQSL.info: its catalogue, your progress toward each award, then the certificates issued to you.
void fetchEqslInfo() {
    Site &s = sites[kEqslInfo];
    unsigned run = ++s.run;
    if (!integrations::usableUser("eqsl-info")) {
        s.awards.clear();
        s.loading = false;
        s.message = tr("Add your eQSL.info API key, with the awards:read scope, in Settings to see its awards and your progress.");
        s.severity = 1;
        s.at = 0;
        return changed();
    }
    s.loading = true;
    changed();
    ADIFEqslInfoGet(@"/awards", ^(NSInteger status, NSString *body, NSString *error) {
        if (run != s.run) return;
        std::string why;
        std::vector<Award> catalogue;
        if (!error && status == 200) catalogue = adif::services::parseEqslInfoAwards(ADIFStd(body), &why);
        if (error || status != 200 || !why.empty())
            return failed(s, trf("eQSL.info's awards didn't come: {why}",
                                 {{"why", why.empty() ? eqslInfoWhy(status, error, body, "awards:read") : why}}));
        auto kept = std::make_shared<std::vector<Award>>(std::move(catalogue));
        ADIFEqslInfoGet(@"/awards/progress", ^(NSInteger st, NSString *progress, NSString *err) {
            if (run != s.run) return;
            auto msg = std::make_shared<std::string>();
            std::string why2;
            if (err || st != 200) *msg = trf("Your progress didn't come: {why}", {{"why", eqslInfoWhy(st, err, progress, "awards:read")}});
            else if (adif::services::applyEqslInfoProgress(ADIFStd(progress), kept.get(), &why2) < 0)
                *msg = trf("Your progress didn't come: {why}", {{"why", why2}});
            ADIFEqslInfoGet(@"/certificates", ^(NSInteger cs, NSString *certs, NSString *cerr) {
                if (run != s.run) return;
                std::string why3;
                int sev = msg->empty() ? -1 : 2;
                if (cs == 403 && !cerr) {  // optional: the key may leave certificates out
                    if (msg->empty()) *msg = tr("Certificates aren't shown: the key lacks the certificates:read scope."), sev = 0;
                } else if (cerr || cs != 200) {
                    if (msg->empty())
                        *msg = trf("Your certificates didn't come: {why}", {{"why", eqslInfoWhy(cs, cerr, certs, "certificates:read")}}), sev = 1;
                } else {
                    adif::services::applyEqslInfoCertificates(ADIFStd(certs), kept.get(), &why3);
                }
                finish(s, std::move(*kept), *msg, sev);
            });
        });
    });
}

// LoTW: the DXCC credits on your DXCC record (qslcards.php), with the LoTW account of Your Station's log.
void fetchLotw() {
    Site &s = sites[kLotw];
    unsigned run = ++s.run;
    const integrations::Integration *lotw = integrations::find("lotw");
    NSString *label = lotw ? integrations::logbookLabel(*lotw, ADIFString(settings::stationCall.get())) : nil;
    if (!label || !integrations::savedUser(*lotw, label)) {
        s.awards.clear();
        s.loading = false;
        s.message = tr("Add your LoTW account in Settings to see your DXCC credits.");
        s.severity = 1;
        s.at = 0;
        return changed();
    }
    s.loading = true;
    changed();
    ADIFLotwDxccCredits(^(NSInteger status, NSString *body, NSString *error) {
        if (run != s.run) return;
        if (error || status != 200) return failed(s, trf("LoTW's DXCC credits didn't come: {why}", {{"why", httpWhy(status, error, "")}}));
        std::string why;
        adif::services::LotwDxccRecord rec;
        std::vector<Award> got = adif::services::parseLotwDxccCredits(ADIFStd(body), &rec, &why);
        if (got.empty()) return failed(s, trf("LoTW didn't send your DXCC credits: {why}", {{"why", why}}));
        std::string msg = trf("DXCC record {call}, {credits}",
                              {{"call", rec.call.empty() ? "?" : rec.call}, {"credits", plural(rec.records, "credit")}});
        if (!rec.updated.empty()) msg += ", " + trf("updated {date}", {{"date", rec.updated}});
        msg += ". " + tr("Honor Roll isn't shown: its mark moves with the current DXCC list.");
        int sev = 0;
        if (!rec.complete) msg = tr("The reply was cut short, so some credits may be missing; Refresh to ask again.") + " " + msg, sev = 1;
        finish(s, std::move(got), msg, sev);
    });
}

// POTA: Your Station's public profile (no sign-in).
void fetchPota() {
    Site &s = sites[kPota];
    unsigned run = ++s.run;
    std::string call = settings::stationCall.get();
    if (call.find_first_not_of(" \t") == std::string::npos) {
        s.awards.clear();
        s.loading = false;
        s.message = tr("Set Your Station's callsign in Settings to see its POTA awards.");
        s.severity = 1;
        s.at = 0;
        return changed();
    }
    s.loading = true;
    changed();
    ADIFPotaProfileGet(ADIFString(call), ^(NSInteger status, NSString *body, NSString *error) {
        if (run != s.run) return;
        if (!error && status == 404) return failed(s, trf("POTA has no profile for {call}.", {{"call", call}}));
        std::string why;
        adif::services::PotaStats stats;
        std::vector<Award> got;
        if (!error && status == 200) got = adif::services::parsePotaProfile(ADIFStd(body), &stats, &why);
        if (error || status != 200 || !why.empty())
            return failed(s, trf("POTA's profile didn't come: {why}", {{"why", httpWhy(status, error, why)}}));
        std::string msg = trf("{call}: {parks} activated, {hunted} hunted.",
                              {{"call", stats.callsign}, {"parks", plural(stats.activatedParks < 0 ? 0 : (size_t)stats.activatedParks, "park")},
                               {"hunted", plural(stats.huntedParks < 0 ? 0 : (size_t)stats.huntedParks, "park")}}) +
                          " " + tr("POTA documents no interface for programs: this is the profile pota.app's own pages read, and it may change.");
        finish(s, std::move(got), msg, 0);
    });
}

// QRZ.com: its four awards counted from the open log's QSOs QRZ.com confirmed (no interface reads QRZ.com's own count).
void countQrz() {
    Site &s = sites[kQrz];
    std::string call = settings::stationCall.get();
    s.website = call.empty() ? "https://www.qrz.com/" : "https://www.qrz.com/db/" + call;  // the Awards tab of your page
    size_t confirmed = 0;
    std::vector<Award> got;
    try {
        NppHandle h = scintilla();
        const adif::LintResult &r = lint(h);
        got = adif::services::qrzLogAwards(text(h), r.model, &ADIFCountries(), &confirmed);
    } catch (...) {
    }
    if (!confirmed) {
        s.awards.clear();
        s.message = trf("No QSOs in {log} are confirmed on QRZ.com (APP_QRZLOG_STATUS C). Import from QRZ.com Logbook writes it.",
                        {{"log", documentName()}});
        s.severity = 1;
    } else {
        s.awards = std::move(got);
        s.message = trf("Counted from the {qsos} in {log} that QRZ.com confirmed. QRZ.com has no interface for programs to read your "
                        "awards, so its own Awards tab decides.",
                        {{"qsos", plural(confirmed, "QSO")}, {"log", documentName()}});
        s.severity = 0;
    }
    s.loading = false;
    s.at = NSDate.date.timeIntervalSince1970;
    changed();
}

// Whose awards a site is asked for: Your Station's callsign for LoTW and POTA, else the account's own.
std::string whose(size_t k) { return k == kLotw || k == kPota ? settings::stationCall.get() : ""; }

}  // namespace

const Site &site(size_t k) {
    restore();
    return sites[k < kSites ? k : 0];
}

bool setUp(size_t k) {
    if (k == kPota) return settings::stationCall.get().find_first_not_of(" \t") != std::string::npos;
    if (k != kLotw) return integrations::usableUser(sites[k].id);
    const integrations::Integration *lotw = integrations::find("lotw");
    NSString *label = lotw ? integrations::logbookLabel(*lotw, ADIFString(settings::stationCall.get())) : nil;
    return label && integrations::savedUser(*lotw, label);
}

void ask(size_t k) {
    restore();
    if (k >= kSites) return;
    Site &s = sites[k];
    s.tried = NSDate.date.timeIntervalSince1970;
    s.triedSetUp = setUp(k);
    if (const std::string who = whose(k); s.who != who) s.who = who, s.awards.clear(), s.at = 0;  // another callsign's no longer
    switch (k) {
        case kClubsota: return fetchClubsota();
        case kEqslInfo: return fetchEqslInfo();
        case kLotw: return fetchLotw();
        case kPota: return fetchPota();
        case kQrz: return countQrz();
    }
}

void askIfOld(size_t k) {
    restore();
    const Site &s = sites[k < kSites ? k : 0];
    if (k == kQrz || s.loading || ADIFOffline()) return;
    const double now = NSDate.date.timeIntervalSince1970;
    const bool same = s.who == whose(k);
    if (same && now - s.at < 86400) return;
    if (same && s.triedSetUp == setUp(k) && now - s.tried < 3600) return;  // it didn't answer: not again within the hour
    ask(k);
}

std::string answeredAt(const Site &s) {
    if (s.at <= 0) return "";
    NSDateFormatter *f = [[NSDateFormatter alloc] init];
    f.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
    f.timeZone = [NSTimeZone timeZoneWithAbbreviation:@"UTC"];
    f.dateFormat = @"yyyy-MM-dd HH:mm";
    const std::string at = ADIFStd([f stringFromDate:[NSDate dateWithTimeIntervalSince1970:s.at]]);
    return at.substr(0, 10) == utcNow("%Y-%m-%d") ? at.substr(11) : at;
}

}  // namespace awardsites
