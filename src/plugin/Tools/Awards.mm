// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// Awards: see Awards.h. Its parts: what a card says, the view of the badges, and the window. The sites are asked by
// Services/AwardSites.h, whose answers it shows.
#import "Tools/Awards.h"

#import "UI/BadgeArt.h"
#import "Services/AwardSites.h"
#import "Foundation/Observe.h"
#import "Foundation/L10n.h"
#import "Foundation/Network.h"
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

// The card's last line: earned (when), how far, or not yet.
std::string standing(const Award &a) {
    if (a.earned) {
        std::string s = a.earnedOn.empty() ? tr("Earned") : trf("Earned {date}", {{"date", shortDate(a.earnedOn)}});
        if (!a.certificate.empty()) s += " · " + trf("certificate {serial}", {{"serial", a.certificate}});
        return s;
    }
    std::string s;
    if (a.progress >= 0 && a.threshold > 0) s = trf("{have} of {need}", {{"have", ADIFCount(a.progress)}, {"need", ADIFCount((double)a.threshold)}});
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

#pragma mark - What the window shows

namespace {

using awardsites::kPota;
using awardsites::kSites;
using awardsites::Site;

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
        const Site &s = awardsites::site(k);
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
        if (s.at > 0 && !s.loading) status += " " + trf("(at {time} UTC)", {{"time", awardsites::answeredAt(s)}});
    }
    [win.view setSections:secs];
    status += std::string(status.empty() ? "" : ". ") +
              tr("Each site's awards are its own. Hover over a badge for what it takes; Refresh asks the sites again.");
    [win.w.pane setStatus:ADIFString(status) severity:worst >= 2 ? 1 : -1];
    win.website.enabled = which >= 0;
    win.website.toolTip = which >= 0 ? ADIFString(awardsites::site((size_t)which).website) : T(@"Choose a site to open its awards page");
}

void fetchAll() {
    win.asked = CFAbsoluteTimeGetCurrent();
    for (size_t k = 0; k < kSites; ++k) awardsites::ask(k);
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
        for (size_t k = 0; k < kSites; ++k) [names addObject:@(awardsites::site((size_t)k).name)];
        win.site = ADIFPopup(names);
        win.site.identifier = @"awards.site";
        win.site.toolTip = T(@"Show one site's awards, or all of them");
        std::string saved = settings::awardsSite.get();
        for (size_t k = 0; k < kSites; ++k)
            if (saved == awardsites::site((size_t)k).id) [win.site selectItemAtIndex:(NSInteger)k + 1];
        win.show = ADIFPopup(@[ @"All awards", @"Earned", @"Not yet earned" ]);
        win.show.identifier = @"awards.show";
        [win.show selectItemAtIndex:settings::awardsShow.get()];
        ADIFOnAction(win.site, ^{
            int k = chosenSite();
            settings::awardsSite.set(k >= 0 ? awardsites::site((size_t)k).id : "");
            refreshView();
        });
        ADIFOnAction(win.show, ^{
            settings::awardsShow.set(win.show.indexOfSelectedItem);
            refreshView();
        });
        [w.pane addOptionRow:@[ ADIFLabel(@"Site:"), win.site, ADIFLabel(@"Show:"), win.show ]];
        ui::observe(ADIFAwardSitesChangedNotification, nil, w, ^(NSNotification *) { refreshView(); });
        win.view = [[ADIFAwardsView alloc] initWithFrame:NSMakeRect(0, 0, 820, 400)];
        win.view.identifier = @"awards.view";
        [w.pane setDocumentView:win.view];
        [w.pane addButton:@"Refresh" trailing:NO action:^{ fetchAll(); }];
        win.settings = [w.pane addButton:@"Settings…" trailing:NO action:^{
            int k = chosenSite();
            if (k < 0)  // all: the first site with something to set up, else the first
                for (size_t i = 0; i < kSites && k < 0; ++i)
                    if (awardsites::site((size_t)i).severity == 1 && !awardsites::site((size_t)i).message.empty()) k = (int)i;
            if (k == kPota) return openSettings(-1);  // Your Station's callsign is all it needs
            openAccount(awardsites::site((size_t)(k < 0 ? 0 : k)).id);
        }];
        win.settings.toolTip = T(@"The site's account in Settings (its token, key or sign-in), or Your Station for POTA");
        win.website = [w.pane addButton:@"Open Awards Page" trailing:YES action:^{
            int k = chosenSite();
            // Through Offline Mode, as every page the plugin opens (Foundation/Network.h); refused, said in the status line.
            if (k >= 0)
                ADIFOpenURL(ADIFString(awardsites::site((size_t)k).website), ^(NSString *why) {
                    [win.w.pane setStatus:why severity:1];
                    [win.w.pane announce:why];
                });
        }];
    }
    [win.w show];
    // The sites asked again only after ten minutes (Refresh asks at once); QRZ.com's count, the open log's, made again each time.
    if (!win.asked || CFAbsoluteTimeGetCurrent() - win.asked > 600) fetchAll();
    else awardsites::ask(awardsites::kQrz);
}

void documentChanged() {
    if (!win.w || !win.w.window.visible) return;
    static int64_t token = 0;
    int64_t mine = ++token;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if (mine != token || !win.w.window.visible) return;
        awardsites::ask(awardsites::kQrz);
    });
}

}  // namespace awards
