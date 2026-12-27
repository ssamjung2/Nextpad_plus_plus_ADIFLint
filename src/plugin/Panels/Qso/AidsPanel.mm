// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// Operating Aids as a panel of its own: see AidsPanel.h and AidsInternal.h. Its parts: the view controller and its page, the panel
// made and shown through its host, the scripts' variables, when the aids are brought up to date, their presses, and their menu.
// What its blocks say is AidsBlocks.mm's.
//
// Identifiers:  aids.window, aids.empty; the lines' aids.* (UI/AidsView.h).
#import "Panels/Qso/AidsInternal.h"

#import <Cocoa/Cocoa.h>

#import "Services/AidScripts.h"
#import "Services/CurrentQso.h"
#import "UI/AidsView.h"
#import "Foundation/Clipboard.h"
#import "Foundation/L10n.h"
#import "Services/Opportunities.h"
#import "Foundation/PluginHost.h"
#import "Services/RunningContest.h"
#import "Services/Satellites.h"
#import "Services/Station.h"
#import "UI/Theme.h"
#import "Foundation/Strings.h"
#import "Foundation/Timers.h"
#import "UI/Controls.h"
#import "Windowing/PanelHost.h"
#import "Windowing/Panels.h"
#import "Windowing/WindowHost.h"
#import "Foundation/Observe.h"
#include "adif_aids.h"
#include "adif_contest.h"
#include "adif_edit.h"
#include "adif_layout.h"
#include "adif_profiles.h"
#include "adif_scripts.h"

#include <algorithm>
#include <cctype>
#include <cstdlib>
#include <initializer_list>
#include <optional>
#include <set>
#include <string>
#include <string_view>
#include <vector>

#pragma mark - The view controller and its page

// The panel's content: the aids from the top of a page that scrolls when they are longer than it, or, with none, why. It knows how high
// its visible area is, which decides how much each block shows, and has the aids brought up to date when that changes.
@interface ADIFAidsPanel : NSViewController
@property(nonatomic, readonly) adif::aids::Height height;
// The aids (a nil title: why there are none) and the menu for a Control-click anywhere in the panel.
- (void)show:(const ADIFAidsContents &)contents menu:(NSMenu *)menu;
@property(nonatomic, readonly) ADIFAidsView *aids;
@end

@interface ADIFAidsDocument : NSView  // the panel's page: the aids from the top
@end
namespace aidspanel {
static void catchUp();
}

@implementation ADIFAidsDocument {
    id _shownAgain;  // its window's occlusion, observed
}
- (BOOL)isFlipped { return YES; }
// The panel shows again (its window back on screen, Nextpad++ active again, or moved to the console): the aids caught up with the
// updates skipped while it was hidden. AppKit posts the occlusion change when a window becomes visible (NSWindow.h).
- (void)viewDidMoveToWindow {
    [super viewDidMoveToWindow];
    if (_shownAgain) [NSNotificationCenter.defaultCenter removeObserver:_shownAgain];
    _shownAgain = nil;
    if (!self.window) return;
    _shownAgain = ui::observe(NSWindowDidChangeOcclusionStateNotification, self.window, self, ^(NSNotification *) { aidspanel::catchUp(); });
    dispatch_async(dispatch_get_main_queue(), ^{ aidspanel::catchUp(); });
}
@end

namespace aidspanel {

static void aidPressed(NSString *action, NSInteger row);
static NSMenu *aidsMenu(aids::Activity activity);

// New QSO's CALL as it stands, in capitals.
static std::string callNow() {
    std::string call = qsoValue("CALL");
    for (char &c : call) c = (char)std::toupper((unsigned char)c);
    return call;
}
// CALL is entered, not being typed: the aids are for it from here on. True when they weren't already.
static bool callEntered() {
    if (!gNewQso.qso) return false;
    gAids.entered = callNow();
    return gAids.entered != gAids.call;
}

static struct {
    ADIFAidsPanel *panel;  // its content, nil until it is first opened
    ADIFPanelHost *host;   // where it shows: its own window, or a console frame
    bool behind;           // an update was skipped while it was hidden
    NSTimer *pass;         // Satellite, shown: its pass and Doppler again every few seconds
} gAidsPanel;

}  // namespace aidspanel

@implementation ADIFAidsPanel {
    NSScrollView *_scroll;
    NSStackView *_page;
    NSTextField *_empty;             // why there are none: New QSO not open
    adif::aids::Height _shownFor;    // the height its contents were made for
}

- (void)loadView {
    _aids = [[ADIFAidsView alloc] initWithPrefix:@"aids"];
    _aids.onAid = ^(NSString *action, NSInteger row) { aidspanel::aidPressed(action, row); };
    _empty = [NSTextField wrappingLabelWithString:T(@"Operating Aids are for the contact in New QSO: open New QSO, and they follow what "
                                                    @"you are doing (Everyday, Hunting, Activating or a satellite's pass).")];
    _empty.font = theme::small();
    _empty.textColor = theme::faint();
    _empty.identifier = @"aids.empty";
    _page = [NSStackView stackViewWithViews:@[ _empty, _aids ]];
    _page.orientation = NSUserInterfaceLayoutOrientationVertical;
    _page.alignment = NSLayoutAttributeLeading;
    _page.spacing = 6;
    _page.edgeInsets = NSEdgeInsetsMake(theme::kMargin, theme::kMargin, theme::kMargin, theme::kMargin);
    _page.translatesAutoresizingMaskIntoConstraints = NO;
    _scroll = [[NSScrollView alloc] initWithFrame:NSMakeRect(0, 0, 360, 440)];
    _scroll.hasVerticalScroller = YES;
    _scroll.autohidesScrollers = YES;
    _scroll.drawsBackground = NO;
    ADIFAidsDocument *doc = [[ADIFAidsDocument alloc] initWithFrame:NSZeroRect];
    doc.translatesAutoresizingMaskIntoConstraints = NO;
    [doc addSubview:_page];
    _scroll.documentView = doc;
    NSClipView *clip = _scroll.contentView;
    [NSLayoutConstraint activateConstraints:@[
        [doc.leadingAnchor constraintEqualToAnchor:clip.leadingAnchor], [doc.topAnchor constraintEqualToAnchor:clip.topAnchor],
        [doc.widthAnchor constraintEqualToAnchor:clip.widthAnchor],
        [_page.topAnchor constraintEqualToAnchor:doc.topAnchor], [_page.leadingAnchor constraintEqualToAnchor:doc.leadingAnchor],
        [_page.trailingAnchor constraintEqualToAnchor:doc.trailingAnchor], [_page.bottomAnchor constraintEqualToAnchor:doc.bottomAnchor],
        [_aids.widthAnchor constraintEqualToAnchor:_page.widthAnchor constant:-2 * theme::kMargin],
        [_empty.widthAnchor constraintEqualToAnchor:_aids.widthAnchor],
    ]];
    self.view = _scroll;
}

- (adif::aids::Height)height { return adif::aids::heightOf(NSHeight(_scroll.contentView.bounds)); }

// Its visible area past one of the two heights: the aids again, for the new one, once this layout is done (they are views of their own).
- (void)viewDidLayout {
    [super viewDidLayout];
    if (self.height == _shownFor) return;
    dispatch_async(dispatch_get_main_queue(), ^{
        if (self.height != self->_shownFor && aidspanel::aidsPanelShown()) aidspanel::updateAids(false, false);
    });
}

- (void)show:(const ADIFAidsContents &)contents menu:(NSMenu *)menu {
    _shownFor = self.height;
    const CGFloat edge = contents.compact ? 8 : theme::kMargin;  // a short panel gives its lines the room
    _page.edgeInsets = NSEdgeInsetsMake(edge, theme::kMargin, edge, theme::kMargin);
    [_aids show:contents menu:menu];
    _scroll.documentView.menu = _scroll.menu = menu;  // the page round the aids, and the panel below them (a click there reaches the scroll view)
    _empty.hidden = contents.title != nil;
}

// For the harness: the aids for an activity by its id (everyday, hunting, activating, satellite) whatever is going on, or as it goes for nil.
+ (void)useActivityForTests:(NSString *)ident {
    std::optional<adif::aids::Activity> activity;
    for (int i = 0; i < adif::aids::kActivityCount; ++i)
        if ([ident isEqualToString:@(std::string(adif::aids::activityId((adif::aids::Activity)i)).c_str())])
            activity = (adif::aids::Activity)i;
    aidspanel::useActivityForTests(activity);
    if (aidspanel::gNewQso.qso) aidspanel::updateAids(false, false);
}

@end

#pragma mark - The panel

namespace aidspanel {

static void makeAidsPanel() {
    if (gAidsPanel.host) return;
    // Links to press, nothing to type: a floating panel (HIG). Titled by its host from its entry in the panel table, as the Panels menu
    // and the console name it. High enough at first for every block.
    NSWindow<ADIFWindowHost> *w = windowing::makeHost(adif::layout::kAids, windowing::HostKind::FloatingPanel, NSMakeRect(0, 0, 360, 440),
                                                      NSWindowStyleMaskTitled | NSWindowStyleMaskClosable | NSWindowStyleMaskResizable, nil,
                                                      @"aids.window");
    w.hidesOnDeactivate = YES;
    gAidsPanel.panel = [[ADIFAidsPanel alloc] init];
    gAidsPanel.host = windowing::hostContent(w, gAidsPanel.panel);  // in this window or a console frame
}

// The aids in their panel (made when it first opens; brought up to date as it shows), in the look the menu chose.
static void showAids(const ADIFAidsContents &contents, std::optional<aids::Activity> activity = std::nullopt) {
    if (!gAidsPanel.panel) return;
    (void)gAidsPanel.panel.view;  // its views, made
    ADIFAidsView *v = gAidsPanel.panel.aids;
    v.textSize = aidsChoice(settings::aidsTextSize.text(), kAidsSizes, 0);
    v.layoutStyle = aidsChoice(settings::aidsLayout.text(), kAidsLayouts, 0);
    v.fontFamily = aidsChoice(settings::aidsFont.text(), kAidsFonts, 0);
    v.tint = activity ? aidsTint(*activity) : nil;
    if (activity) v.displayColours = aidsDisplayColours(*activity);
    [gAidsPanel.panel show:contents menu:activity ? aidsMenu(*activity) : nil];
}

// No host until the panel is first made: nil answers false.
bool aidsPanelShown() { return gAidsPanel.host.shown; }
void openAidsPanel() {
    makeAidsPanel();
    [gAidsPanel.host show];
    callEntered();
    if (gNewQso.qso) updateAids(true, false);
    else showAids({});  // no New QSO yet: why there are none
}
void closeAidsPanel() {
    if (aidsPanelShown()) [gAidsPanel.host hide];  // in the console, its frame closes
}

// Your station's fields come from New QSO's own rows, then the profile's and the activation's, then the log's last record's (when
// New QSO carries them); your call and grid last from Settings' Your Station.
sc::Values scriptValues() {
    sc::Values v;
    auto upper = [](std::string s) {
        for (char &c : s) c = (char)std::toupper((unsigned char)c);
        return s;
    };
    adif::FieldList mine = station::stationFields(), carried;
    std::string_view text;
    try {
        if (gNewQso.qso) {
            NppHandle h = adifhost::scintilla();
            text = adifhost::text(h);
            if (settings::qsoCarryHidden.get()) carried = adif::hiddenStationFields(text, adifhost::lint(h).model, {});
        }
    } catch (...) {
    }
    auto station = [&](const char *name) -> std::string {
        if (gNewQso.qso)
            for (const adif::QsoField &q : gNewQso.qsoFields)
                if (q.name == name && !qsoValue(name).empty()) return qsoValue(name);
        for (const auto &f : mine)
            if (f.first == name && !f.second.empty()) return f.second;
        for (const auto &f : carried)
            if (f.first == name && !f.second.empty()) return f.second;
        return "";
    };
    if (gNewQso.qso) {
        v["CALL"] = upper(qsoValue("CALL"));
        for (const char *f : {"NAME", "QTH", "RST_SENT", "RST_RCVD", "BAND", "MODE", "FREQ"}) v[f] = qsoValue(f);
        if (v["CALL"] == gAids.earlierFor && !gAids.history.empty())
            for (const AidsEarlierQso &q : gAids.history) {  // the newest that has them
                if (v["NAME"].empty() && !q.name.empty()) v["NAME"] = q.name;
                if (v["QTH"].empty() && !q.qth.empty()) v["QTH"] = q.qth;
            }
    }
    std::string me = station("STATION_CALLSIGN");
    if (me.empty()) me = station("OPERATOR");
    if (me.empty()) me = settings::stationCall.get();
    v["MYCALL"] = upper(me);
    std::string grid = station("MY_GRIDSQUARE");
    if (grid.empty()) grid = settings::stationGrid.get();
    v["MYGRID"] = grid, v["MYGRID4"] = grid.substr(0, std::min<size_t>(4, grid.size()));
    v["MYSTATE"] = station("MY_STATE"), v["MYRIG"] = station("MY_RIG"), v["MYANT"] = station("MY_ANTENNA"), v["MYPWR"] = station("TX_PWR");
    std::string park = station("MY_POTA_REF");
    if (park.empty() && !station("MY_SIG").empty()) park = station("MY_SIG_INFO");
    if (park.empty()) park = station("MY_WWFF_REF");
    if (park.empty()) park = station("MY_SOTA_REF");
    v["MYPARK"] = park;
    // The chosen profile's Station Facts.
    adif::StationProfile profile;
    std::vector<adif::StationProfile> profiles = station::profiles();
    NSInteger chosen = station::chosenProfile();
    if (chosen > 0 && (size_t)chosen <= profiles.size()) profile = profiles[(size_t)chosen - 1];
    v["MYNAME"] = !profile.fact("NAME").empty() ? profile.fact("NAME") : station("MY_NAME");
    v["MYQTH"] = !profile.fact("QTH").empty() ? profile.fact("QTH") : station("MY_CITY");
    v["MYLICENSED"] = profile.fact("LICENSED"), v["MYAGE"] = profile.fact("AGE"), v["MYWX"] = profile.fact("WEATHER");
    v["MYCLUB"] = profile.fact("CLUB"), v["MYABOUT"] = profile.fact("ABOUT");
    if (!v["CALL"].empty()) v["CALL_PHONETIC"] = sc::phonetic(v["CALL"]);
    if (!v["MYCALL"].empty()) v["MYCALL_PHONETIC"] = sc::phonetic(v["MYCALL"]);
    // The running contest: the report when its exchange has one, the next serial, the rest (twice, for keyboard contests).
    adif::ContestSetup cs = runningcontest::setup();
    if (cs.preset != adif::ContestPreset::None && gNewQso.qso) {
        v["CONTEST"] = adif::contestName(cs);
        int serial = 0;
        try {
            NppHandle h = adifhost::scintilla();
            if (adif::contestSerial(cs)) serial = adif::nextSerial(adifhost::text(h), adifhost::lint(h).model, adif::contestIdFor(cs));
        } catch (...) {
        }
        std::string rest;
        for (const auto &f : adif::contestFields(cs, [gNewQso.qso values], serial))
            if (f.first == "STX_STRING") rest = f.second;
        const adif::ContestDef *def = cs.preset == adif::ContestPreset::Defined ? adif::findContestDef(cs.contestId) : nullptr;
        bool report = cs.preset == adif::ContestPreset::Serial || (def && def->rst);
        std::string rst = report ? v["RST_SENT"] : "", number = serial > 0 ? std::to_string(serial) : "";
        auto join = [](std::initializer_list<std::string> parts) {
            std::string out;
            for (const std::string &p : parts)
                if (!p.empty()) out += (out.empty() ? "" : " ") + p;
            return out;
        };
        if (serial > 0) v["SERIAL"] = number;
        v["EXCH"] = join({rst, number, rest});
        v["EXCH_TWICE"] = join({rst, number, number, rest, rest});
    }
    return v;
}

void scriptsChanged() {
    if (gNewQso.qso) updateAids(false, false);
}

// While the panel shows a satellite: it and its Doppler followed, and its data kept fresh, if the Map's layer was ever ticked (nothing
// is fetched for the aids alone).
static void followSatellite(bool on) {
    constexpr double kEvery = 5;
    satellites::setWanted(satellites::Client::Aids, on && settings::mapSatellites.get());
    if (on == (gAidsPanel.pass != nil)) return;
    [gAidsPanel.pass invalidate];
    gAidsPanel.pass = on ? ui::every(kEvery, nil, ^(NSTimer *) { updateAids(false, false); }) : nil;
}

void updateAids(bool pause, bool logged) {
    if (!gNewQso.qso) return;
    const std::string call = callNow();
    const bool another = call != gAids.call;
    if (another && !call.empty() && !currentqso::settled() && call != gAids.entered) return;  // being typed
    gAids.call = call;
    const aids::Activity activity = aidsActivity();
    const aids::Moment moment = logged ? aids::Moment::Logged : pause || another ? aids::Moment::Settled : aids::Moment::None;
    // Hidden (closed, never opened, or its window away while Nextpad++ isn't active): the blocks read the log and are for no one.
    if (!aidsPanelShown()) {
        try {
            aidsFollow(activity, moment);
        } catch (...) {
        }
        gAidsPanel.behind = true;
        return followSatellite(false);
    }
    gAidsPanel.behind = false;
    followSatellite(activity == aids::Activity::Satellite);
    ADIFAidsContents contents;
    try {
        contents = aidsContents(activity, gAidsPanel.panel ? gAidsPanel.panel.height : aids::Height::Middle, moment);
    } catch (...) {  // the log is too large to read, or gone: the title alone
        contents.title = T(@"Operating Aids");
        gAids.lines.clear();
    }
    showAids(contents, activity);
}

// Shown again after updates were skipped: brought up to date, the suggestions as they followed the contact meanwhile.
static void catchUp() {
    if (gAidsPanel.behind && aidsPanelShown() && gNewQso.qso) updateAids(false, false);
}

// The suggestions chosen again at once (Skip, Dismiss, Note, an option changed), for the call as it stands.
static void aidsAfresh() {
    gAids.suggester.chooseAgain();
    callEntered();
    updateAids(false, false);
}
// The dismissed suggestions back, every activity's.
static void bringBackDismissed() {
    settings::aidsDismissed.clear();
    aidsAfresh();
}

// A step's script copied: as its line shows it ({VARIABLE}s with no value as they stand), as plain text. The step after it opens, and
// VoiceOver is told: nothing else on screen says so but the steps.
static void copyStep(size_t i) {
    const AidsStep step = gAids.scripts[i];
    NSPasteboard *pb = clipboard::pasteboard();
    [pb clearContents];
    [pb setString:ADIFString(step.text) forType:NSPasteboardTypeString];
    gAids.steps.copy(i);
    updateAids(false, false);
    const size_t open = gAids.steps.open();
    NSString *name = ADIFString(step.title);
    NSString *said = open == i || open >= gAids.scripts.size()
                         ? TF(@"Copied: {name}", @{@"name" : name})  // the last one: it stays open
                         : TF(@"Copied: {name}. Next: {next}", @{@"name" : name, @"next" : ADIFString(gAids.scripts[open].title)});
    NSAccessibilityPostNotificationWithUserInfo(
        NSApp, NSAccessibilityAnnouncementRequestedNotification,
        @{NSAccessibilityAnnouncementKey : said, NSAccessibilityPriorityKey : @(NSAccessibilityPriorityHigh)});
}

void aidPressed(NSString *action, NSInteger row) {
    if ([action isEqualToString:@"hide"] || [action isEqualToString:@"show"]) {
        gAids.hidden = [action isEqualToString:@"hide"];
        return aidsAfresh();
    }
    if ([action isEqualToString:@"next"]) {  // Hunting: the next opportunity, chosen on the map
        opportunities::nextOpportunity(1);
        return updateAids(false, false);
    }
    if ([action isEqualToString:@"use"]) {  // Satellite: its fields in New QSO
        newqso::useSpot(std::vector<std::pair<std::string, std::string>>(gAids.satelliteFields));
        return updateAids(false, false);
    }
    if ([action isEqualToString:@"restore"]) return bringBackDismissed();
    const AidsLine line = row >= 0 && (size_t)row < gAids.lines.size() ? gAids.lines[(size_t)row] : AidsLine();
    switch (line.kind) {
        case AidsLine::Nothing: return;
        case AidsLine::BandPlan:
        case AidsLine::QCodes: {
            bool &open = line.kind == AidsLine::BandPlan ? gAids.bandPlanOpen : gAids.qCodesOpen;
            open = !open;
            return updateAids(false, false);
        }
        case AidsLine::Step:
            if (line.index >= gAids.scripts.size()) return;
            if ([action isEqualToString:@"copy"]) return copyStep(line.index);
            if ([action isEqualToString:@"dismiss"])  // (the menu's Scripts ticks it again)
                return aidscripts::setShown(gAids.scripts[line.index].id, false);
            gAids.steps.choose(line.index);
            return updateAids(false, false);
        case AidsLine::Suggestion: break;
    }
    if (line.index >= gAids.shown.size()) return;
    const aids::Prompt &p = *gAids.shown[line.index].prompt;
    if ([action isEqualToString:@"skip"]) {
        gAids.suggester.skip(p);
    } else if ([action isEqualToString:@"dismiss"]) {
        std::set<std::string> d = aidsDismissed();
        d.insert(p.id);
        std::string v;
        for (const std::string &t : d) v += (v.empty() ? "" : ",") + t;
        settings::aidsDismissed.set(v);
    } else if ([action isEqualToString:@"note"]) {
        // A few words in NOTES (or COMMENT), the caret after them: yours to finish, or to delete.
        std::string field = aidsNoteField();
        if (field.empty() || !*p.note) return;
        [gNewQso.qso appendText:tr(p.note) toField:field];
    }
    aidsAfresh();
}

// Operating Aids' menu (Control-click the aids), for the activity, whose own its choices are: how many suggestions, when they change,
// which topics; Hunting's opportunities; the scripts and their mode; your QSOs with the call before; Reference during a contact; the
// text size and the aids' look; the dismissed suggestions.
static NSMenu *aidsMenu(aids::Activity activity) {
    NSMenu *menu = [[NSMenu alloc] init];
    menu.autoenablesItems = NO;
    auto submenu = [](NSMenu *in, NSString *title) {
        NSMenu *sub = [[NSMenu alloc] initWithTitle:title];
        sub.autoenablesItems = NO;
        [in addItemWithTitle:title action:nil keyEquivalent:@""].submenu = sub;
        return sub;
    };
    auto heading = [](NSMenu *in, NSString *title) {
        if (@available(macOS 14.0, *)) [in addItem:[NSMenuItem sectionHeaderWithTitle:title]];
        else [in addItemWithTitle:title action:nil keyEquivalent:@""].enabled = NO;
    };
    auto choice = [](NSMenu *in, NSString *title, bool on, void (^choose)(void)) {
        NSMenuItem *i = [in addItemWithTitle:title action:nil keyEquivalent:@""];
        i.state = on ? NSControlStateValueOn : NSControlStateValueOff;
        ADIFBlockMenuItem(i, choose);
        return i;
    };
    // Whose the choices that follow are: the activity's, each with its own.
    heading(menu, TF(@"For {activity}", @{@"activity" : T(ADIFString(aids::activityTitle(activity)))}));
    // A choice kept under a declaration's key (or an activity's own, in its family); by value: the block keeps its own copies.
    auto keep = [](std::string key, std::string value) {
        return ^{
            settings::setTextNamed(key, value);
            aidsAfresh();
        };
    };
    aids::Level level = aids::parseLevel(settings::aidsLevel.text(aids::activityKey(activity)));
    NSMenu *at = submenu(menu, T(@"Suggestions at once"));
    for (aids::Level l : {aids::Level::Off, aids::Level::Minimal, aids::Level::Standard, aids::Level::More}) {  // "Off", "1", "2", "3"
        choice(at, l == aids::Level::Off ? T(@"Off##aids") : @(aids::shown(l)).stringValue, level == l,
               keep(settings::aidsLevel.key(aids::activityKey(activity)), std::string(aids::levelId(l))));
    }
    aids::Timing timing = aids::parseTiming(settings::aidsTiming.text(aids::activityKey(activity)));
    NSMenu *when = submenu(menu, T(@"New suggestions"));
    static NSString *const kTimings[] = {N(@"At natural pauses (a new call, a QSO logged)"), N(@"After each QSO"), N(@"Only when I press Skip")};
    for (int i = 0; i < 3; ++i)
        choice(when, T(kTimings[i]), timing == (aids::Timing)i,
               keep(settings::aidsTiming.key(aids::activityKey(activity)), std::string(aids::timingId((aids::Timing)i))));
    NSMenu *topics = submenu(menu, T(@"Topics"));
    std::set<std::string> off = aidsTopicsOff(activity);
    for (int i = 0; i < aids::kCategoryCount; ++i) {
        aids::Category c = (aids::Category)i;
        bool any = false;  // a topic this activity has prompts for
        for (const aids::Prompt &p : aids::library()) any |= p.category == c && (p.activities & aids::activityBit(activity, aidsContest()));
        if (!any) continue;
        std::string id(aids::categoryId(c));
        NSMenuItem *t = choice(topics, T(ADIFString(aids::categoryTitle(c))), !off.count(id), ^{
            std::set<std::string> now = aidsTopicsOff(activity);
            if (now.count(id)) now.erase(id);
            else now.insert(id);
            saveTopicsOff(activity, now);
            aidsAfresh();
        });
        if (!aids::onAtFirst(c)) t.toolTip = T(@"Off at first: a personal topic, for when the other operator brings it up");
        if (c == aids::Category::Practice)
            t.toolTip = T(@"Listening first, identifying, the DX Code of Conduct, contest and POTA practice: each says where it comes from");
    }
    if (activity == aids::Activity::Hunting) {
        bool shown = settings::aidsOpportunities.get();
        choice(menu, T(@"Show the Opportunities"), shown, keep(settings::aidsOpportunities.key(), shown ? "0" : "1"));
    }
    [menu addItem:NSMenuItem.separatorItem];

    // Scripts: the ones for this activity and mode, ticked when shown; the mode; Edit Scripts.
    NSMenu *scripts = submenu(menu, T(@"Scripts"));
    std::optional<sc::ModeGroup> group = aidsModeGroup();
    std::string chosenMode = settings::aidsScriptsMode.get();
    if (group) {
        heading(scripts, TF(@"For {activity}, {mode}", @{@"activity" : T(ADIFString(aids::activityTitle(activity))),
                                                          @"mode" : T(ADIFString(sc::modeGroupTitle(*group)))}));
        std::vector<sc::Script> all = aidscripts::all();
        size_t listed = 0;
        for (const sc::Script &s : all) {
            if (!(s.activities & aids::activityBit(activity, aidsContest())) || !(s.modes & sc::modeBit(*group))) continue;
            std::string id = s.id;
            bool shown = s.shown;
            NSMenuItem *mi = choice(scripts, ADIFString(aidscripts::titleOf(s)), shown, ^{ aidscripts::setShown(id, !shown); });
            mi.toolTip = ADIFString(aidscripts::textOf(s));
            mi.indentationLevel = 1;
            ++listed;
        }
        if (!listed) [scripts addItemWithTitle:T(@"None for this activity and mode") action:nil keyEquivalent:@""].enabled = NO;
        [scripts addItem:NSMenuItem.separatorItem];
    }
    NSMenu *mode = submenu(scripts, T(@"Mode"));
    std::optional<sc::ModeGroup> fromQso = sc::modeGroupOf(qsoValue("MODE"), qsoValue("SUBMODE"));
    choice(mode, fromQso ? TF(@"From New QSO's Mode ({mode})", @{@"mode" : T(ADIFString(sc::modeGroupTitle(*fromQso)))}) : T(@"From New QSO's Mode"),
           !sc::parseModeGroup(chosenMode), keep(settings::aidsScriptsMode.key(), ""));
    [mode addItem:NSMenuItem.separatorItem];
    for (int i = 0; i < sc::kModeGroupCount; ++i) {
        sc::ModeGroup m = (sc::ModeGroup)i;
        choice(mode, T(ADIFString(sc::modeGroupTitle(m))), chosenMode == sc::modeGroupId(m),
               keep(settings::aidsScriptsMode.key(), std::string(sc::modeGroupId(m))));
    }
    NSMenuItem *edit = [scripts addItemWithTitle:T(@"Edit Scripts…") action:nil keyEquivalent:@""];
    ADIFBlockMenuItem(edit, ^{ adifhost::openEditScripts(); });
    NSMenuItem *facts = [scripts addItemWithTitle:T(@"Station Facts…") action:nil keyEquivalent:@""];
    facts.toolTip = T(@"Your name, QTH, rig, antenna, weather and more, as the scripts say them: in the station profile New QSO uses");
    ADIFBlockMenuItem(facts, ^{ station::cmdStationFacts(); });

    // Before: how many of your QSOs with the call are listed.
    NSMenu *before = submenu(menu, T(@"Previous QSOs"));
    static NSString *const kHistory[] = {N(@"None##history"), N(@"The Last One"), N(@"The Last Three"), N(@"The Last Ten")};
    size_t history = aidsHistoryCount(activity);
    for (size_t i = 0; i < kAidsHistory.size(); ++i)
        choice(before, T(kHistory[i]), history == (size_t)std::atoi(kAidsHistory[i]),
               keep(settings::aidsHistory.key(aids::activityKey(activity)), kAidsHistory[i]));

    // Reference: there with no contact in hand; asked for, in a panel high enough, with one too.
    const bool high = gAidsPanel.panel.height == aids::Height::Tall;
    NSMenuItem *reference = choice(menu, T(@"Show the Reference During a Contact"), gAids.reference, ^{
        gAids.reference = !gAids.reference;
        aidsAfresh();
    });
    reference.enabled = high;
    reference.toolTip = high ? T(@"The band plan for New QSO's band, and the Q-codes: there anyway while no contact is in hand")
                             : T(@"Make the panel taller first: there is room for it with no contact in hand alone");
    [menu addItem:NSMenuItem.separatorItem];

    // How the aids look.
    NSMenu *size = submenu(menu, T(@"Text Size"));
    static NSString *const kSizes[] = {N(@"Small"), N(@"Medium##size"), N(@"Large")};
    int sizeNow = aidsChoice(settings::aidsTextSize.text(), kAidsSizes, 0);
    for (int i = 0; i < 3; ++i) choice(size, T(kSizes[i]), sizeNow == i, keep(settings::aidsTextSize.key(), kAidsSizes[(size_t)i]));
    NSMenu *look = submenu(menu, T(@"Prompt Style"));
    heading(look, T(@"Layout"));
    static NSString *const kLayouts[] = {N(@"List"), N(@"Cards"), N(@"Status Display")};
    int layoutNow = aidsChoice(settings::aidsLayout.text(), kAidsLayouts, 0);
    static NSString *const kLayoutTips[] = {N(@"Each line with its symbol, the blocks one under another"),
                                            N(@"Each block on a card of its own, tinted in the colour"),
                                            N(@"A dark block lit in the colour, as the Clocks are, the same in light and dark")};
    for (int i = 0; i < 3; ++i) {
        NSMenuItem *l = choice(look, T(kLayouts[i]), layoutNow == i, keep(settings::aidsLayout.key(), kAidsLayouts[(size_t)i]));
        l.indentationLevel = 1;
        l.toolTip = T(kLayoutTips[i]);
    }
    heading(look, T(@"Font"));
    static NSString *const kFonts[] = {N(@"System"), N(@"Rounded"), N(@"Monospaced"), N(@"Serif")};
    int fontNow = aidsChoice(settings::aidsFont.text(), kAidsFonts, 0);
    for (int i = 0; i < 4; ++i) choice(look, T(kFonts[i]), fontNow == i, keep(settings::aidsFont.key(), kAidsFonts[(size_t)i])).indentationLevel = 1;
    heading(look, T(@"Colour"));
    static NSString *const kColours[] = {N(@"Plain"), N(@"The Activity's"), N(@"Accent Colour"), N(@"Green"), N(@"Amber"), N(@"Blue")};
    int colourNow = aidsChoice(settings::aidsColour.text(), kAidsColours, 0);
    for (int i = 0; i < 6; ++i) {
        NSMenuItem *c = choice(look, T(kColours[i]), colourNow == i, keep(settings::aidsColour.key(), kAidsColours[(size_t)i]));
        c.indentationLevel = 1;
        if (i == 1) c.toolTip = T(@"Everyday purple, Hunting orange, Activating green, Satellite teal");
    }

    [menu addItem:NSMenuItem.separatorItem];
    size_t dismissed = aidsDismissed().size();
    NSMenuItem *back = [menu addItemWithTitle:dismissed ? TF(@"Bring Back Dismissed Suggestions ({n})", @{@"n" : @(dismissed)})
                                                        : T(@"Bring Back Dismissed Suggestions")
                                       action:nil
                                keyEquivalent:@""];
    back.enabled = dismissed > 0;
    ADIFBlockMenuItem(back, ^{ bringBackDismissed(); });
    return menu;
}

}  // namespace aidspanel
