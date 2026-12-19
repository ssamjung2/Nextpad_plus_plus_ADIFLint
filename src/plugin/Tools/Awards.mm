// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// Awards: see Awards.h. Its parts: what a card says, the view of the badges, the sites, asking each site, and the window.
#import "Tools/Awards.h"

#import "UI/BadgeArt.h"
#import "Services/Country.h"
#import "Foundation/L10n.h"
#import "Foundation/Network.h"
#import "Services/Integrations.h"
#import "Services/Lookup.h"
#import "Foundation/PluginHost.h"
#import "UI/Theme.h"
#import "Foundation/Strings.h"
#import "Tools/TaskWindow.h"
#import "UI/Controls.h"

#include "adif_services.h"

#include <algorithm>
#include <cctype>
#include <cmath>
#include <cstdlib>
#include <string>
#include <utility>
#include <vector>

using adif::services::Award;
using namespace adifhost;

#pragma mark - What a card says

namespace {

// What the view shows of a site: its name, what it says, and the awards the filter keeps.
struct Section {
    std::string title, subtitle, message;
    int severity = -1;  // the message's: -1 none, 0 a note, 1 something to do, 2 a failure
    std::vector<Award> awards;
};

// "#CD7F32" as a colour; the accent colour when there is none.
NSColor *colourOf(const std::string &hex) {
    if (hex.size() != 7 || hex[0] != '#') return theme::accent();
    return theme::srgb((int)std::strtoul(hex.c_str() + 1, nullptr, 16));
}

// "Activator · 10 unique parks": what the award takes, in the site's own words.
std::string requirement(const Award &a) {
    std::string cat = a.category, metric = a.metric;
    if (!cat.empty()) cat[0] = (char)std::toupper((unsigned char)cat[0]);
    for (char &c : metric)
        if (c == '_') c = ' ';
    if (metric == "qsos") metric = "QSOs";
    std::string need = a.threshold >= 0 ? std::to_string(a.threshold) + (metric.empty() ? "" : " " + metric) : metric;
    return cat.empty() ? need : need.empty() ? cat : cat + " · " + need;
}

// "2026-10-01" from "2026-10-01T12:00:00Z"; as it came otherwise.
std::string shortDate(const std::string &d) { return d.size() >= 10 && d[4] == '-' && d[7] == '-' ? d.substr(0, 10) : d; }

// How far toward it (0-1), or -1 when the site doesn't say.
double awardFraction(const Award &a) {
    if (a.percent >= 0) return std::min(1.0, a.percent / 100);
    if (a.progress >= 0 && a.threshold > 0) return std::min(1.0, a.progress / (double)a.threshold);
    return -1;
}

std::string grouped(double v) {
    std::string s = std::to_string((long long)std::llround(v));
    for (int i = (int)s.size() - 3; i > 0; i -= 3) s.insert((size_t)i, ",");
    return s;
}

// The card's last line: earned (when), how far, or not yet.
std::string standing(const Award &a) {
    if (a.earned) {
        std::string s = a.earnedOn.empty() ? tr("Earned") : trf("Earned {date}", {{"date", shortDate(a.earnedOn)}});
        if (!a.certificate.empty()) s += " · " + trf("certificate {serial}", {{"serial", a.certificate}});
        return s;
    }
    std::string s;
    if (a.progress >= 0 && a.threshold > 0) s = trf("{have} of {need}", {{"have", grouped(a.progress)}, {"need", grouped((double)a.threshold)}});
    if (a.percent >= 0) s += (s.empty() ? "" : " · ") + std::to_string((int)std::floor(a.percent)) + "%";
    return s.empty() ? tr("Not yet") : s;
}

}  // namespace

#pragma mark - The view of the badges

@interface ADIFAwardsView : NSView <NSViewToolTipOwner>
- (void)setSections:(std::vector<Section>)sections;
@end

@implementation ADIFAwardsView {
    std::vector<Section> _sections;
    CGFloat _laidOutWidth;
    struct Tip {
        NSRect rect;
        std::string text;
    };
    std::vector<Tip> _tips;
    std::vector<std::pair<NSRect, std::string>> _spokenCards;  // each badge, for VoiceOver
    NSMutableArray *_elements;
}

- (BOOL)isFlipped {
    return YES;
}

- (void)setSections:(std::vector<Section>)sections {
    _sections = std::move(sections);
    _laidOutWidth = -1;
    [self relayout];
}

- (void)setFrameSize:(NSSize)size {
    [super setFrameSize:size];
    if (size.width != _laidOutWidth) [self relayout];
}

- (void)relayout {
    CGFloat width = NSWidth(self.frame);
    if (width <= 0) return;
    _laidOutWidth = width;
    _tips.clear();
    _spokenCards.clear();
    CGFloat height = [self paint:NO];
    if (std::fabs(NSHeight(self.frame) - height) > 0.5) [super setFrameSize:NSMakeSize(width, height)];
    [self removeAllToolTips];
    // The view is the tips' owner, and gives each its text by number: AppKit doesn't keep the owner it is given, so a string
    // made here would be gone when the tip shows (a crash in NSToolTipManager).
    for (size_t i = 0; i < _tips.size(); ++i) [self addToolTipRect:_tips[i].rect owner:self userData:(void *)(intptr_t)i];
    // VoiceOver: a summary, and each badge as a line it can read.
    std::string spoken;
    for (const Section &s : _sections) {
        spoken += (spoken.empty() ? "" : ". ") + s.title + ": " + s.subtitle;
        if (!s.message.empty()) spoken += ". " + s.message;
    }
    self.accessibilityRole = NSAccessibilityGroupRole;
    self.accessibilityLabel = ADIFString(spoken.empty() ? tr("No awards to show yet.") : spoken);
    _elements = [NSMutableArray array];
    for (const auto &c : _spokenCards) {
        NSAccessibilityElement *e = [[NSAccessibilityElement alloc] init];
        e.accessibilityRole = NSAccessibilityStaticTextRole;
        e.accessibilityLabel = ADIFString(c.second);
        e.accessibilityParent = self;
        e.accessibilityFrameInParentSpace = c.first;
        [_elements addObject:e];
    }
    self.accessibilityChildren = _elements;
    self.needsDisplay = YES;
}

- (NSString *)view:(NSView *)view stringForToolTip:(NSToolTipTag)tag point:(NSPoint)point userData:(void *)data {
    size_t i = (size_t)(intptr_t)data;
    return i < _tips.size() ? ADIFString(_tips[i].text) : @"";
}

- (void)drawRect:(NSRect)dirty {
    [NSColor.windowBackgroundColor setFill];
    NSRectFill(self.bounds);
    std::vector<Tip> kept = _tips;
    auto spoken = _spokenCards;
    [self paint:YES];
    _tips = kept;
    _spokenCards = spoken;
}

- (void)viewDidChangeEffectiveAppearance {
    [super viewDidChangeEffectiveAppearance];
    self.needsDisplay = YES;
}

// Lays the sections out top to bottom, drawing them when `draw`; their height.
- (CGFloat)paint:(BOOL)draw {
    // A tile for each award: its badge, then its name, what it takes and where you stand, centred under it.
    const CGFloat margin = 20, gap = 14, cardMin = 168, cardH = 246, badge = 136;
    const CGFloat width = _laidOutWidth > 0 ? _laidOutWidth : NSWidth(self.bounds), inner = std::max<CGFloat>(120, width - 2 * margin);
    const int cols = std::max(1, (int)std::floor((inner + gap) / (cardMin + gap)));
    const CGFloat cardW = (inner - gap * (cols - 1)) / cols;
    NSColor *ink = NSColor.labelColor, *quiet = theme::faint();
    CGFloat y = margin;
    // Text in a box `w` wide, at most `lines` lines; its height.
    auto text = [&](const std::string &s, CGFloat x, CGFloat top, CGFloat w, NSFont *font, NSColor *colour, int lines,
                    NSTextAlignment align = NSTextAlignmentNatural) {
        NSString *str = ADIFString(s);
        NSMutableParagraphStyle *p = [[NSMutableParagraphStyle alloc] init];
        p.lineBreakMode = lines == 1 ? NSLineBreakByTruncatingTail : NSLineBreakByWordWrapping;
        p.alignment = align;
        NSDictionary *a = @{NSFontAttributeName : font, NSForegroundColorAttributeName : colour, NSParagraphStyleAttributeName : p};
        CGFloat lineH = std::ceil(font.ascender - font.descender + font.leading);
        CGFloat maxH = lines > 0 ? lineH * lines : 10000;
        NSRect r = [str boundingRectWithSize:NSMakeSize(w, maxH) options:NSStringDrawingUsesLineFragmentOrigin attributes:a];
        CGFloat h = std::min(maxH, std::ceil(NSHeight(r)));
        if (draw)
            [str drawWithRect:NSMakeRect(x, top, w, h)
                      options:NSStringDrawingUsesLineFragmentOrigin | NSStringDrawingTruncatesLastVisibleLine
                   attributes:a];
        return h;
    };
    if (_sections.empty()) y += text(tr("Choose a site."), margin, y, inner, theme::body(), quiet, 0);
    for (size_t k = 0; k < _sections.size(); ++k) {
        const Section &sec = _sections[k];
        if (k) y += 26;
        y += text(sec.title, margin, y, inner, theme::title3(NSFontWeightSemibold), ink, 1) + 2;
        if (!sec.subtitle.empty()) y += text(sec.subtitle, margin, y, inner, theme::small(), quiet, 0);
        if (!sec.message.empty())
            y += 4 + text(sec.message, margin, y + 4, inner, theme::small(NSFontWeightMedium), theme::severity(sec.severity), 0);
        y += 12;
        for (size_t i = 0; i < sec.awards.size(); ++i) {
            const Award &a = sec.awards[i];
            CGFloat x = margin + (CGFloat)(i % (size_t)cols) * (cardW + gap), top = y + (CGFloat)(i / (size_t)cols) * (cardH + gap);
            NSRect card = NSMakeRect(x, top, cardW, cardH);
            std::string need = requirement(a), stand = standing(a);
            double f = awardFraction(a);
            if (draw) {
                NSBezierPath *box = [NSBezierPath bezierPathWithRoundedRect:NSInsetRect(card, 0.5, 0.5) xRadius:12 yRadius:12];
                [NSColor.controlBackgroundColor setFill];
                [box fill];
                [(a.earned ? [colourOf("#C9A227") colorWithAlphaComponent:0.65] : theme::separator()) setStroke];
                box.lineWidth = a.earned ? 1.5 : 1;
                [box stroke];
                ADIFDrawBadge(adif::services::badgeLook(a), a.colour, a.earned, NSMakeRect(x, top + 12, cardW, badge));
            }
            const CGFloat tx = x + 10, tw = cardW - 20;
            CGFloat ty = top + 12 + badge + 10;
            ty += text(a.name, tx, ty, tw, theme::body(NSFontWeightSemibold), ink, 2, NSTextAlignmentCenter) + 2;
            if (!need.empty()) text(need, tx, ty, tw, theme::small(), quiet, 1, NSTextAlignmentCenter);
            CGFloat barY = top + cardH - 14, standY = barY - 6 - std::ceil(theme::small().ascender - theme::small().descender);
            text(stand, tx, standY, tw, theme::small(a.earned ? NSFontWeightSemibold : NSFontWeightRegular), a.earned ? theme::fine() : quiet, 1,
                 NSTextAlignmentCenter);
            if (draw && (f >= 0 || a.earned)) {  // how far: a thin bar, full when earned
                double v = a.earned ? 1 : f;
                NSRect track = NSMakeRect(x + 18, barY, cardW - 36, 4);
                [theme::separator() setFill];
                [[NSBezierPath bezierPathWithRoundedRect:track xRadius:2 yRadius:2] fill];
                if (v > 0) {
                    [(a.earned ? theme::fine() : theme::accent()) setFill];
                    [[NSBezierPath bezierPathWithRoundedRect:NSMakeRect(NSMinX(track), barY, std::max<CGFloat>(4, NSWidth(track) * v), 4)
                                                     xRadius:2
                                                     yRadius:2] fill];
                }
            }
            std::string tip = a.name;
            if (!a.description.empty()) tip += "\n" + a.description;
            if (!need.empty()) tip += "\n" + trf("What it takes: {need}", {{"need", need}});
            if (a.tier > 0) tip += "\n" + trf("Tier {n} of its series", {{"n", std::to_string(a.tier)}});
            if (!a.status.empty()) tip += "\n" + trf("Status: {status}", {{"status", a.status}});
            tip += "\n" + stand;
            _tips.push_back({card, tip});
            _spokenCards.push_back({card, a.name + ". " + (need.empty() ? "" : need + ". ") + stand});
        }
        if (!sec.awards.empty()) y += (CGFloat)((sec.awards.size() + (size_t)cols - 1) / (size_t)cols) * (cardH + gap) - gap;
    }
    return y + margin;
}

@end

#pragma mark - The sites

namespace {

// The sites with awards, in the order shown. eQSL.cc's eAwards, HamAward's and HAMLOG's awards are not among them: each is
// shown only on its website, and none documents an interface for programs (eqsl.cc/QSLcard/Programming.cfm, hamaward.cloud
// and hamlog.online, read 2026-11-07, as docs/USER_GUIDE.md's "Awards" says).
struct Site {
    const char *id = "";       // the catalog's integration ("pota": none, Your Station's callsign is enough)
    const char *name = "";
    const char *note = "";     // whose awards they are
    std::string website;       // its awards page
    std::vector<Award> awards;
    std::string message;  // what is missing, or what went wrong ("" fine)
    int severity = -1;    // the message's, as Section's
    bool loading = false, asked = false;
    std::string fetched;  // HH:MM UTC of the last answer
    unsigned run = 0;     // the round of asking an answer belongs to: an answer from an earlier round is ignored
};
Site site(const char *id, const char *name, const char *note, const char *website) {
    Site s;
    s.id = id, s.name = name, s.note = note, s.website = website;
    return s;
}
Site sites[] = {
    site("clubsota", "ClubsOTA", N_("ClubsOTA's own awards: an independent club programme, not affiliated with Parks on the Air."),
         "https://clubsota.app/awards"),
    site("eqsl-info", "eQSL.info", N_("eQSL.info's own awards: not ARRL's, CQ's or eQSL.cc's."), "https://www.eqsl.info/awards"),
    site("lotw", "LoTW", N_("ARRL's DXCC awards, from the credits LoTW has granted to your DXCC record."),
         "https://lotw.arrl.org/"),
    site("pota", "POTA", N_("Parks on the Air's awards for Your Station's callsign: those earned, then the next tiers."),
         "https://pota.app/user/achievements/earned"),
    site("qrz-logbook", "QRZ.com", N_("QRZ.com's own awards, counted from the open log's QSOs that QRZ.com confirmed: an estimate."),
         "https://www.qrz.com/"),
};
constexpr size_t kSites = sizeof sites / sizeof sites[0];
enum { kClubsota, kEqslInfo, kLotw, kPota, kQrz };

struct {
    ADIFTaskWindow *w = nil;
    ADIFAwardsView *view = nil;
    NSPopUpButton *site = nil, *show = nil;
    NSButton *website = nil, *settings = nil;
    double asked = 0;  // when the sites were last asked (CFAbsoluteTime)
} win;

// The site the popup chooses, or -1 for all of them.
int chosenSite() { return win.site ? (int)win.site.indexOfSelectedItem - 1 : -1; }

void refreshView() {
    if (!win.w) return;
    int which = chosenSite();
    NSInteger filter = win.show.indexOfSelectedItem;  // 0 all, 1 earned, 2 not yet
    std::vector<Section> secs;
    std::string status;
    int worst = -1;
    for (size_t k = 0; k < kSites; ++k) {
        if (which >= 0 && (size_t)which != k) continue;
        const Site &s = sites[k];
        Section sec;
        sec.title = s.name;
        size_t earned = (size_t)std::count_if(s.awards.begin(), s.awards.end(), [](const Award &a) { return a.earned; });
        std::string count = trf("{earned} of {awards} earned", {{"earned", std::to_string(earned)}, {"awards", plural(s.awards.size(), "award")}});
        sec.subtitle = s.awards.empty() ? tr(s.note) : count + " · " + tr(s.note);
        if (s.loading) sec.message = trf("Asking {site}…", {{"site", s.name}}), sec.severity = -1;
        else sec.message = s.message, sec.severity = s.severity;
        for (const Award &a : s.awards)
            if (filter == 0 || (filter == 1) == a.earned) sec.awards.push_back(a);
        if (!s.loading && sec.awards.empty() && !s.awards.empty())
            sec.message += std::string(sec.message.empty() ? "" : " ") + (filter == 1 ? tr("None earned yet.") : tr("None left to earn."));
        secs.push_back(std::move(sec));
        std::string line = s.loading ? trf("{site}: asking…", {{"site", s.name}})
                           : !s.awards.empty() ? trf("{site}: {count}", {{"site", s.name}, {"count", count}})
                           : !s.message.empty() ? trf("{site}: see below", {{"site", s.name}})
                                                : "";
        if (!line.empty()) status += (status.empty() ? "" : "; ") + line;
        if (!s.loading && !s.message.empty()) worst = std::max(worst, s.severity);
        if (!s.fetched.empty() && !s.loading) status += " " + trf("(at {time} UTC)", {{"time", s.fetched}});
    }
    [win.view setSections:secs];
    status += std::string(status.empty() ? "" : ". ") +
              tr("Each site's awards are its own. Hover over a badge for what it takes; Refresh asks the sites again.");
    [win.w.pane setStatus:ADIFString(status) severity:worst >= 2 ? 1 : -1];
    win.website.enabled = which >= 0;
    win.website.toolTip = which >= 0 ? ADIFString(sites[which].website) : T(@"Choose a site to open its awards page");
}

#pragma mark - Asking each site

void finish(Site &s, std::vector<Award> awards, std::string message, int severity) {
    adif::services::sortAwards(&awards);
    s.awards = std::move(awards);
    s.message = std::move(message);
    s.severity = s.message.empty() ? -1 : severity;
    s.loading = false;
    s.fetched = utcNow("%H:%M");
    refreshView();
}

void failed(Site &s, const std::string &message) {
    s.loading = false;
    s.message = message;
    s.severity = 2;
    s.fetched = utcNow("%H:%M");
    refreshView();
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
    s.asked = true;
    refreshView();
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
    s.asked = true;
    if (!integrations::usableUser("eqsl-info")) {
        s.awards.clear();
        s.loading = false;
        s.message = tr("Add your eQSL.info API key, with the awards:read scope, in Settings to see its awards and your progress.");
        s.severity = 1;
        s.fetched.clear();
        return refreshView();
    }
    s.loading = true;
    refreshView();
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
    s.asked = true;
    const integrations::Integration *lotw = integrations::find("lotw");
    NSString *label = lotw ? integrations::logbookLabel(*lotw, ADIFString(settings::stationCall.get())) : nil;
    if (!label || !integrations::savedUser(*lotw, label)) {
        s.awards.clear();
        s.loading = false;
        s.message = tr("Add your LoTW account in Settings to see your DXCC credits.");
        s.severity = 1;
        s.fetched.clear();
        return refreshView();
    }
    s.loading = true;
    refreshView();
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
    s.asked = true;
    std::string call = settings::stationCall.get();
    if (call.find_first_not_of(" \t") == std::string::npos) {
        s.awards.clear();
        s.loading = false;
        s.message = tr("Set Your Station's callsign in Settings to see its POTA awards.");
        s.severity = 1;
        s.fetched.clear();
        return refreshView();
    }
    s.loading = true;
    refreshView();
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
    s.asked = true;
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
    s.fetched = utcNow("%H:%M");
}

void fetchAll() {
    win.asked = CFAbsoluteTimeGetCurrent();
    fetchClubsota();
    fetchEqslInfo();
    fetchLotw();
    fetchPota();
    countQrz();
    refreshView();
}

}  // namespace

#pragma mark - The window

namespace awards {

void cmdAwards() {
    if (!win.w) {
        ADIFTaskWindow *w = [[ADIFTaskWindow alloc] initWithTitle:@"Awards" identifier:@"awards.window" size:NSMakeSize(860, 620) headline:NO];
        win.w = w;
        NSMutableArray<NSString *> *names = [NSMutableArray arrayWithObject:@"All sites"];
        for (size_t k = 0; k < kSites; ++k) [names addObject:@(sites[k].name)];
        win.site = ADIFPopup(names);
        win.site.identifier = @"awards.site";
        win.site.toolTip = T(@"Show one site's awards, or all of them");
        std::string saved = settings::awardsSite.get();
        for (size_t k = 0; k < kSites; ++k)
            if (saved == sites[k].id) [win.site selectItemAtIndex:(NSInteger)k + 1];
        win.show = ADIFPopup(@[ @"All awards", @"Earned", @"Not yet earned" ]);
        win.show.identifier = @"awards.show";
        [win.show selectItemAtIndex:settings::awardsShow.get()];
        ADIFOnAction(win.site, ^{
            int k = chosenSite();
            settings::awardsSite.set(k >= 0 ? sites[k].id : "");
            refreshView();
        });
        ADIFOnAction(win.show, ^{
            settings::awardsShow.set(win.show.indexOfSelectedItem);
            refreshView();
        });
        [w.pane addOptionRow:@[ ADIFLabel(@"Site:"), win.site, ADIFLabel(@"Show:"), win.show ]];
        win.view = [[ADIFAwardsView alloc] initWithFrame:NSMakeRect(0, 0, 820, 400)];
        win.view.identifier = @"awards.view";
        [w.pane setDocumentView:win.view];
        [w.pane addButton:@"Refresh" trailing:NO action:^{ fetchAll(); }];
        win.settings = [w.pane addButton:@"Settings…" trailing:NO action:^{
            int k = chosenSite();
            if (k < 0)  // all: the first site with something to set up, else the first
                for (size_t i = 0; i < kSites && k < 0; ++i)
                    if (sites[i].severity == 1 && !sites[i].message.empty()) k = (int)i;
            if (k == kPota) return openSettings(-1);  // Your Station's callsign is all it needs
            openAccount(sites[k < 0 ? 0 : k].id);
        }];
        win.settings.toolTip = T(@"The site's account in Settings (its token, key or sign-in), or Your Station for POTA");
        win.website = [w.pane addButton:@"Open Awards Page" trailing:YES action:^{
            int k = chosenSite();
            // Through Offline Mode, as every page the plugin opens (Foundation/Network.h); refused, said in the status line.
            if (k >= 0)
                ADIFOpenURL(ADIFString(sites[k].website), ^(NSString *why) {
                    [win.w.pane setStatus:why severity:1];
                    [win.w.pane announce:why];
                });
        }];
    }
    [win.w show];
    // The sites asked again only after ten minutes (Refresh asks at once); QRZ.com's count, the open log's, made again each time.
    if (!win.asked || CFAbsoluteTimeGetCurrent() - win.asked > 600) fetchAll();
    else countQrz(), refreshView();
}

void documentChanged() {
    if (!win.w || !win.w.window.visible) return;
    static int64_t token = 0;
    int64_t mine = ++token;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if (mine != token || !win.w.window.visible) return;
        countQrz();
        refreshView();
    });
}

}  // namespace awards
