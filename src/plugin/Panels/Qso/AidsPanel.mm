// Operating Aids as a panel of its own: its page, the aids as things are, and its menu.
#import "Panels/Qso/AidsInternal.h"

#import <Cocoa/Cocoa.h>

#import "Services/AidScripts.h"
#import "UI/AidsView.h"
#import "Foundation/Clipboard.h"
#import "Foundation/L10n.h"
#import "Foundation/Network.h"
#import "UI/Night.h"
#import "Services/Opportunities.h"
#import "Foundation/PluginHost.h"
#import "Services/RunningContest.h"
#import "Services/Spots.h"
#import "Services/Station.h"
#import "UI/Theme.h"
#import "Foundation/Strings.h"
#import "UI/Controls.h"
#import "Windowing/PanelHost.h"
#import "Windowing/Panels.h"
#import "Windowing/WindowHost.h"
#import "Foundation/Observe.h"
#include "Scintilla.h"
#include "adif_aids.h"
#include "adif_contest.h"
#include "adif_edit.h"
#include "adif_layout.h"
#include "adif_profiles.h"
#include "adif_scripts.h"
#include "adif_styles.h"

#include <algorithm>
#include <cctype>
#include <cstdlib>
#include <initializer_list>
#include <optional>
#include <set>
#include <string>
#include <string_view>
#include <vector>

// ── Operating Aids as a panel of its own ──

@interface ADIFAidsDocument : NSView  // the panel's page: the aids from the top
@end
@implementation ADIFAidsDocument
- (BOOL)isFlipped { return YES; }
@end

namespace aidspanel {

static void aidPressed(NSString *action, NSInteger row);
static NSMenu *aidsMenu(adif::styles::OperatingStyle style);

// New QSO's CALL as it is now, in capitals.
static std::string callNow() {
    std::string call = qsoValue("CALL");
    for (char &c : call) c = (char)std::toupper((unsigned char)c);
    return call;
}
// CALL is entered, not being typed: the aids are for it from now on. Whether they weren't already.
static bool callEntered() {
    if (!gNewQso.qso) return false;
    gAids.entered = callNow();
    return gAids.entered != gAids.call;
}

static struct {
    ADIFAidsView *view;
    ADIFAidsDocument *document;
    NSTextField *empty;  // why there are none: no style chosen, or New QSO not open
    ADIFPanelHost *host;  // the panel's content (its scroll view) a view controller, shown through its host
} gAidsPanel;

static void makeAidsPanel() {
    if (gAidsPanel.host) return;
    // Links to press, nothing to type: a floating panel (HIG). Titled by its host from its entry in the panel table, as the Panels menu
    // and the console name it.
    NSWindow<ADIFWindowHost> *w = windowing::makeHost(adif::layout::kAids, windowing::HostKind::FloatingPanel, NSMakeRect(0, 0, 360, 280),
                                                      NSWindowStyleMaskTitled | NSWindowStyleMaskClosable | NSWindowStyleMaskResizable, nil,
                                                      @"aids.window");
    w.hidesOnDeactivate = YES;
    w.contentMinSize = NSMakeSize(300, 140);  // the panel table's least width for its frame, and room for its title in every language
    gAidsPanel.view = [[ADIFAidsView alloc] initWithPrefix:@"aids"];
    gAidsPanel.view.onAid = ^(NSString *action, NSInteger row) { aidPressed(action, row); };
    gAidsPanel.empty = [NSTextField wrappingLabelWithString:T(@"Operating Aids come with an operating style (Social, Chasing, Contest or Portable, in the "
                                                              @"Map's toolbar), for the contact in New QSO.")];
    gAidsPanel.empty.font = theme::small();
    gAidsPanel.empty.textColor = theme::faint();
    gAidsPanel.empty.identifier = @"aids.empty";
    NSStackView *page = [NSStackView stackViewWithViews:@[ gAidsPanel.empty, gAidsPanel.view ]];
    page.orientation = NSUserInterfaceLayoutOrientationVertical;
    page.alignment = NSLayoutAttributeLeading;
    page.spacing = 6;
    page.edgeInsets = NSEdgeInsetsMake(kADIFMargin, kADIFMargin, kADIFMargin, kADIFMargin);
    page.translatesAutoresizingMaskIntoConstraints = NO;
    NSScrollView *scroll = [[NSScrollView alloc] initWithFrame:NSZeroRect];
    scroll.hasVerticalScroller = YES;
    scroll.autohidesScrollers = YES;
    scroll.drawsBackground = NO;
    ADIFAidsDocument *doc = gAidsPanel.document = [[ADIFAidsDocument alloc] initWithFrame:NSZeroRect];
    doc.translatesAutoresizingMaskIntoConstraints = NO;
    [doc addSubview:page];
    scroll.documentView = doc;
    NSClipView *clip = scroll.contentView;
    [NSLayoutConstraint activateConstraints:@[
        [doc.leadingAnchor constraintEqualToAnchor:clip.leadingAnchor], [doc.topAnchor constraintEqualToAnchor:clip.topAnchor],
        [doc.widthAnchor constraintEqualToAnchor:clip.widthAnchor],
        [page.topAnchor constraintEqualToAnchor:doc.topAnchor], [page.leadingAnchor constraintEqualToAnchor:doc.leadingAnchor],
        [page.trailingAnchor constraintEqualToAnchor:doc.trailingAnchor], [page.bottomAnchor constraintEqualToAnchor:doc.bottomAnchor],
        [gAidsPanel.view.widthAnchor constraintEqualToAnchor:page.widthAnchor constant:-2 * kADIFMargin],
        [gAidsPanel.empty.widthAnchor constraintEqualToAnchor:gAidsPanel.view.widthAnchor],
    ]];
    gAidsPanel.host = windowing::hostContent(w, scroll);  // in this window or a console frame
    ui::observe(NSWindowWillCloseNotification, w, nil,  // its window closed: the Map's button follows
                ^(NSNotification *) { ADIFPanelShownChanged(); });
    // CALL left before the lookup answers: the call has settled, and the form's check (0.15 s after the last key) brings the aids.
    ui::observe(NSControlTextDidEndEditingNotification, nil, nil, ^(NSNotification *) {
        if (callEntered()) newqso::scheduleQsoCheck();
    });
}

// The aids in their panel (made when it first opens; kept up to date while it is closed), in the
// look the menu chose.
static void showAids(NSString *title, const std::vector<ADIFAidRow> &rows, NSMenu *menu, BOOL hidden,
                     std::optional<adif::styles::OperatingStyle> style = std::nullopt) {
    if (!gAidsPanel.view) return;
    ADIFAidsView *v = gAidsPanel.view;
    v.textSize = aidsChoice(settings::aidsTextSize.text(), kAidsSizes, 0);
    v.layoutStyle = aidsChoice(settings::aidsLayout.text(), kAidsLayouts, 0);
    v.fontFamily = aidsChoice(settings::aidsFont.text(), kAidsFonts, 0);
    v.tint = style ? aidsTint(*style) : nil;
    if (style) v.displayColours = aidsDisplayColours(*style);
    [v setTitle:title rows:rows menu:menu hidden:hidden];
    gAidsPanel.document.menu = menu;  // the page round the aids, and the panel below them (a click there reaches the scroll view)
    gAidsPanel.document.enclosingScrollView.menu = menu;
    gAidsPanel.empty.hidden = title != nil;
}

// Through its host (none until it is first made): its own window, or its frame in the console.
bool aidsPanelShown() { return gAidsPanel.host.shown; }
void openAidsPanel() {
    makeAidsPanel();
    [gAidsPanel.host show];
    callEntered();
    if (gNewQso.qso) updateAids(true, false);
    else showAids(nil, {}, nil, NO);  // no New QSO yet: why there are none
}
void closeAidsPanel() {
    if (aidsPanelShown()) [gAidsPanel.host hide];  // in the console, its frame closes
}

// The scripts' variables now: New QSO's fields (the call's name and QTH from your last QSO with them
// when New QSO has none), your station's (New QSO's own, then the profile's and the activation's,
// then the log's last record's), the profile's Station Facts, and the running contest's exchange.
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

// The aids as things are: the style's facts (Chasing's opportunities, Portable's state, the contest),
// your QSOs with the call before, the scripts for the mode, and the suggestions (moved on at a natural
// pause: a new call, a QSO logged; or only after each QSO; or only on Skip, as their timing says).
// `pause`: a natural pause now; `logged`: a QSO was just logged. While a call is being typed nothing
// changes: it counts once it settles, looked up (0.6 s after the last key), or its field left.
void updateAids(bool pause, bool logged) {
    if (!gNewQso.qso) return;
    const std::string call = callNow();
    const bool another = call != gAids.call;
    if (another && !call.empty() && call != gNewQso.lookup.call && call != gAids.entered) return;  // being typed
    gAids.call = call;
    std::optional<adif::styles::OperatingStyle> style = aidsStyle();
    if (!style) return showAids(nil, {}, nil, NO);
    if (gAids.hidden) return showAids(T(@"Operating Aids: hidden"), {}, aidsMenu(*style), YES, style);
    aids::Level level = aids::parseLevel(settings::aidsLevel.text(aidsStyleKey(*style)));
    aids::Timing timing = aids::parseTiming(settings::aidsTiming.text(aidsStyleKey(*style)));
    std::vector<ADIFAidRow> rows;
    std::vector<std::string> scriptIds, scriptTexts;
    try {
        NppHandle h = adifhost::scintilla();
        aidsEarlier(h, call);
        if (level != aids::Level::Off) {
            if (*style == adif::styles::OperatingStyle::Chasing) {  // the opportunities (adif_chase.h, ranked on the Map)
                if (settings::aidsOpportunities.get())
                    for (const opportunities::ChaseLine &l : opportunities::chaseLines(call, qsoValue("FREQ"), qsoValue("MODE"))) {
                        ADIFAidRow r;
                        r.text = l.text, r.severity = l.severity, r.symbol = ADIFString(l.symbol), r.next = l.next;
                        rows.push_back(r);
                    }
                if (gQsoState.duplicate && !call.empty()) {
                    ADIFAidRow d;
                    d.text = trf("A duplicate: {call} is in the log today on this band and mode", {{"call", call}});
                    d.severity = 2, d.symbol = @"exclamationmark.triangle";
                    rows.insert(rows.begin(), d);
                }
            } else if (*style == adif::styles::OperatingStyle::Portable) {
                aidsSync(h);
                aids::PortableState ps;
                ps.activation = station::activationProgress(adifhost::text(h), adifhost::lint(h).model);
                ps.callEntered = !call.empty();
                ps.duplicate = gQsoState.duplicate;
                ps.missing = gQsoState.missing;
                ps.saved = !adifhost::sci(h, SCI_GETMODIFY);
                ps.offline = ADIFOffline();
                ps.services = gAids.services;
                ps.waiting = gAids.waiting;
                ps.spots = spotfeeds::wanted();
                static NSString *const kSymbols[] = {@"flag.checkered", @"checkmark.circle", @"doc.on.doc", @"internaldrive",
                                                     @"arrow.triangle.2.circlepath", @"wifi.slash", @"antenna.radiowaves.left.and.right"};
                for (const aids::Cue &c : aids::portableCues(ps)) {
                    ADIFAidRow r;
                    r.text = c.text, r.severity = c.severity, r.symbol = kSymbols[c.kind];
                    rows.push_back(r);
                }
            } else if (*style == adif::styles::OperatingStyle::Contest) {  // the contest, its exchange, a duplicate
                adif::ContestSetup cs = runningcontest::setup();
                ADIFAidRow r;
                r.symbol = @"flag.checkered";
                if (cs.preset == adif::ContestPreset::None) {
                    r.text = tr("No contest is running: Contest… in New QSO chooses one, and its exchange");
                    r.severity = 1;
                    rows.push_back(r);
                } else {
                    r.text = runningcontest::label();
                    rows.push_back(r);
                    std::string theirs;
                    for (const std::string &f : adif::contestRows(cs)) theirs += (theirs.empty() ? "" : ", ") + f;
                    if (!theirs.empty()) {
                        ADIFAidRow t;
                        t.symbol = @"arrow.down.circle";
                        t.text = trf("Copy their exchange: {fields}", {{"fields", theirs}});
                        rows.push_back(t);
                    }
                    if (!call.empty()) {
                        ADIFAidRow d;
                        d.symbol = gQsoState.duplicate ? @"exclamationmark.triangle" : @"checkmark.circle";
                        d.text = gQsoState.duplicate ? trf("A duplicate: {call} is in the log ({rule})", {{"call", call}, {"rule", adif::dupeRuleText(cs)}})
                                                     : trf("Not a duplicate ({rule})", {{"rule", adif::dupeRuleText(cs)}});
                        d.severity = gQsoState.duplicate ? 2 : 0;
                        rows.push_back(d);
                    }
                }
            }
            // Before: your QSOs with them in this log, the newest few, and what you noted.
            size_t history = aidsHistoryCount(*style);
            if (!call.empty() && history > 0) {
                ADIFAidRow r;
                r.symbol = gAids.earlier ? @"clock.arrow.circlepath" : @"sparkles";
                r.text = gAids.earlier ? trp("Before: {n} QSO with {call}, the last {last}", "Before: {n} QSOs with {call}, the last {last}",
                                             (long long)gAids.earlier, {{"call", call}, {"last", gAids.lastQso}})
                                       : trf("First QSO with {call} in this log", {{"call", call}});
                rows.push_back(r);
                for (size_t k = 0; k < gAids.history.size() && k < history; ++k) {
                    const AidsEarlierQso &q = gAids.history[k];
                    std::string line = q.when;
                    auto part = [&](const std::string &p) {
                        if (!p.empty()) line += "  ·  " + p;
                    };
                    part(q.band + (q.band.empty() || q.mode.empty() ? "" : " ") + q.mode);
                    part(q.name + (q.name.empty() || q.qth.empty() ? "" : ", ") + q.qth);
                    part(q.sent.empty() && q.rcvd.empty() ? "" : q.sent + "/" + q.rcvd);
                    ADIFAidRow e;
                    e.symbol = @"clock";
                    e.text = line;
                    e.why = q.notes;
                    rows.push_back(e);
                }
                if (!gAids.earlierNotes.empty()) {
                    ADIFAidRow n;
                    n.symbol = @"note.text";
                    std::string notes = gAids.earlierNotes.size() > 160 ? gAids.earlierNotes.substr(0, 157) + "…" : gAids.earlierNotes;
                    n.text = trf("Your notes then: {notes}", {{"notes", notes}});
                    n.why = gAids.earlierNotes;
                    rows.push_back(n);
                }
            }
            // The scripts for the style and mode, before a contact or during one, written out.
            std::optional<sc::ModeGroup> group = aidsModeGroup();
            if (!group) {
                ADIFAidRow r;
                r.symbol = @"text.quote";
                std::string mode = qsoValue("MODE");
                r.text = mode.empty() ? tr("Scripts follow New QSO's MODE, and none is set yet (the menu's Scripts can choose the mode)")
                                      : trf("No scripts for {mode}: its program makes its own messages (the menu's Scripts can choose a mode)",
                                            {{"mode", mode}});
                rows.push_back(r);
            } else {
                std::vector<sc::Script> all = aidscripts::all();
                std::vector<const sc::Script *> list = sc::applicable(all, aids::styleBit(*style), *group, call.empty());
                if (!list.empty()) {
                    ADIFAidRow head;
                    head.heading = true;
                    head.symbol = @"text.quote";
                    head.text = trf(call.empty() ? "Scripts, before a contact · {mode}" : "Scripts · {mode}", {{"mode", tr(sc::modeGroupTitle(*group))}});
                    head.why = tr("Written out with New QSO's fields and your station's: a {VARIABLE} still showing has no value yet. "
                                  "Control-click for which scripts show, or Edit Scripts.");
                    rows.push_back(head);
                    sc::Values values = scriptValues();
                    for (const sc::Script *s : list) {
                        std::vector<std::string> missing;
                        ADIFAidRow r;
                        r.title = aidscripts::titleOf(*s);
                        r.text = sc::fill(aidscripts::textOf(*s), values, &missing);
                        if (!missing.empty()) {
                            std::string names;
                            for (const std::string &m : missing) names += (names.empty() ? "{" : ", {") + m + "}";
                            r.why = trf("Not known yet: {variables} (New QSO, or the profile's Station Facts)", {{"variables", names}});
                        }
                        scriptIds.resize(rows.size() + 1);
                        scriptIds[rows.size()] = s->id;
                        scriptTexts.resize(rows.size() + 1);
                        scriptTexts[rows.size()] = r.text;
                        rows.push_back(r);
                    }
                }
            }
        }
        // The suggestions for this contact, moved on when their timing says so; not while the panel is closed, where nobody sees them.
        aids::Context c;
        c.style = *style;
        c.call = call;
        c.name = !qsoValue("NAME").empty();
        c.qth = !qsoValue("QTH").empty();
        c.report = !qsoValue("RST_SENT").empty() && !qsoValue("RST_RCVD").empty();
        c.notes = qsoValue("NOTES") + " " + qsoValue("COMMENT");
        c.earlierNotes = gAids.earlierNotes;
        c.earlier = gAids.earlier;
        c.dismissed = aidsDismissed();
        c.off = aidsTopicsOff(*style);
        for (const aids::Prompt &p : aids::library()) c.noteWords.push_back(*p.note ? tr(p.note) : std::string());
        c.level = level;
        std::optional<sc::ModeGroup> group = aidsModeGroup();
        c.modes = group ? sc::modeBit(*group) : 0;
        const aids::Moment moment = logged ? aids::Moment::Logged : pause || another ? aids::Moment::Settled : aids::Moment::None;
        gAids.shown = gAids.suggester.update(c, timing, moment, aidsPanelShown());
        std::string noteField = aidsNoteField();
        gAids.facts = rows.size();
        for (const aids::Suggestion &x : gAids.shown) {
            ADIFAidRow r;
            r.text = tr(x.prompt->text), r.why = x.why, r.suggestion = true;
            if (x.prompt->category == aids::Category::Practice) r.symbol = @"checkmark.seal";
            r.note = *x.prompt->note && !noteField.empty();
            rows.push_back(r);
        }
        if (aids::allDismissed(c)) {
            ADIFAidRow r;
            r.text = tr("No suggestions left: you have dismissed them all"), r.symbol = @"bubble.left", r.restore = true;
            rows.push_back(r);
        }
    } catch (...) {
    }
    scriptIds.resize(rows.size());
    scriptTexts.resize(rows.size());
    gAids.scriptIds = scriptIds;
    gAids.scriptTexts = scriptTexts;
    NSString *title = level == aids::Level::Off ? T(@"Operating Aids: off") : T(@"Operating Aids");
    showAids(title, rows, aidsMenu(*style), NO, style);
}

// Choose the suggestions again now (Skip, Dismiss, Note, an option changed), for the call as it stands.
static void aidsAfresh() {
    gAids.suggester.chooseAgain();
    callEntered();
    updateAids(false, false);
}
// The dismissed suggestions back, every style's.
static void bringBackDismissed() {
    settings::aidsDismissed.clear();
    aidsAfresh();
}

void aidPressed(NSString *action, NSInteger row) {
    std::optional<adif::styles::OperatingStyle> style = aidsStyle();
    if ([action isEqualToString:@"hide"] || [action isEqualToString:@"show"]) {
        gAids.hidden = [action isEqualToString:@"hide"];
        return aidsAfresh();
    }
    if ([action isEqualToString:@"next"]) {  // Chasing: the next opportunity, chosen on the map
        opportunities::nextOpportunity(1);
        return updateAids(false, false);
    }
    if ([action isEqualToString:@"restore"]) return bringBackDismissed();
    const bool script = row >= 0 && (size_t)row < gAids.scriptIds.size() && !gAids.scriptIds[(size_t)row].empty();
    if ([action isEqualToString:@"copy"]) {  // a script as the row shows it ({VARIABLE}s with no value as they stand), as plain text
        if (!script) return;
        NSPasteboard *pb = clipboard::pasteboard();
        [pb clearContents];
        [pb setString:ADIFString(gAids.scriptTexts[(size_t)row]) forType:NSPasteboardTypeString];
        return;  // the aids have no status line to say so: the clipboard is all that changes
    }
    if ([action isEqualToString:@"dismiss"] && script)
        return aidscripts::setShown(gAids.scriptIds[(size_t)row], false);  // a script: not shown (the menu's Scripts ticks it again)
    if (!style || row < (NSInteger)gAids.facts || (size_t)row - gAids.facts >= gAids.shown.size()) return;
    const aids::Prompt &p = *gAids.shown[(size_t)row - gAids.facts].prompt;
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

// Operating Aids' menu (Control-click the aids): how many suggestions, when they change, which
// topics; Chasing's opportunities; the scripts and their mode; your QSOs with the call before; the
// text size and the aids' look; the field's own switches in Portable; the dismissed suggestions.
static NSMenu *aidsMenu(adif::styles::OperatingStyle style) {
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
    // A choice kept under a declaration's key (or a style's own, in its family); by value: the block keeps its own copies.
    auto keep = [](std::string key, std::string value) {
        return ^{
            settings::setTextNamed(key, value);
            aidsAfresh();
        };
    };
    aids::Level level = aids::parseLevel(settings::aidsLevel.text(aidsStyleKey(style)));
    NSMenu *at = submenu(menu, T(@"Suggestions at once"));
    for (aids::Level l : {aids::Level::Off, aids::Level::Minimal, aids::Level::Standard, aids::Level::More}) {  // "Off", "1", "2", "3"
        choice(at, l == aids::Level::Off ? T(@"Off##aids") : @(aids::shown(l)).stringValue, level == l,
               keep(settings::aidsLevel.key(aidsStyleKey(style)), std::string(aids::levelId(l))));
    }
    aids::Timing timing = aids::parseTiming(settings::aidsTiming.text(aidsStyleKey(style)));
    NSMenu *when = submenu(menu, T(@"New suggestions"));
    static NSString *const kTimings[] = {N(@"At natural pauses (a new call, a QSO logged)"), N(@"After each QSO"), N(@"Only when I press Skip")};
    for (int i = 0; i < 3; ++i)
        choice(when, T(kTimings[i]), timing == (aids::Timing)i,
               keep(settings::aidsTiming.key(aidsStyleKey(style)), std::string(aids::timingId((aids::Timing)i))));
    NSMenu *topics = submenu(menu, T(@"Topics"));
    std::set<std::string> off = aidsTopicsOff(style);
    for (int i = 0; i < aids::kCategoryCount; ++i) {
        aids::Category c = (aids::Category)i;
        bool any = false;  // a topic this style has prompts for
        for (const aids::Prompt &p : aids::library()) any |= p.category == c && (p.styles & aids::styleBit(style));
        if (!any) continue;
        std::string id(aids::categoryId(c));
        NSMenuItem *t = choice(topics, T(ADIFString(aids::categoryTitle(c))), !off.count(id), ^{
            std::set<std::string> now = aidsTopicsOff(style);
            if (now.count(id)) now.erase(id);
            else now.insert(id);
            saveTopicsOff(style, now);
            aidsAfresh();
        });
        if (!aids::onAtFirst(c)) t.toolTip = T(@"Off at first: a personal topic, for when the other operator brings it up");
        if (c == aids::Category::Practice)
            t.toolTip = T(@"Listening first, identifying, the DX Code of Conduct, contest and POTA practice: each says where it comes from");
    }
    if (style == adif::styles::OperatingStyle::Chasing) {
        bool shown = settings::aidsOpportunities.get();
        choice(menu, T(@"Show the Opportunities"), shown, keep(settings::aidsOpportunities.key(), shown ? "0" : "1"));
    }
    [menu addItem:NSMenuItem.separatorItem];

    // Scripts: the ones for this style and mode, ticked when shown; the mode; Edit Scripts.
    NSMenu *scripts = submenu(menu, T(@"Scripts"));
    std::optional<sc::ModeGroup> group = aidsModeGroup();
    std::string chosenMode = settings::aidsScriptsMode.get();
    if (group) {
        heading(scripts, TF(@"For {style}, {mode}", @{@"style" : T(ADIFString(adif::styles::title(style))), @"mode" : T(ADIFString(sc::modeGroupTitle(*group)))}));
        std::vector<sc::Script> all = aidscripts::all();
        size_t listed = 0;
        for (const sc::Script &s : all) {
            if (!(s.styles & aids::styleBit(style)) || !(s.modes & sc::modeBit(*group))) continue;
            std::string id = s.id;
            bool shown = s.shown;
            NSMenuItem *mi = choice(scripts, ADIFString(aidscripts::titleOf(s)), shown, ^{ aidscripts::setShown(id, !shown); });
            mi.toolTip = ADIFString(aidscripts::textOf(s));
            mi.indentationLevel = 1;
            ++listed;
        }
        if (!listed) [scripts addItemWithTitle:T(@"None for this style and mode") action:nil keyEquivalent:@""].enabled = NO;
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
    size_t history = aidsHistoryCount(style);
    for (size_t i = 0; i < kAidsHistory.size(); ++i)
        choice(before, T(kHistory[i]), history == (size_t)std::atoi(kAidsHistory[i]),
               keep(settings::aidsHistory.key(aidsStyleKey(style)), kAidsHistory[i]));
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
    static NSString *const kLayoutTips[] = {N(@"Each line with its symbol, the groups under their headings"),
                                            N(@"Each line on a card of its own, tinted in the colour, the groups under their headings"),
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
    static NSString *const kColours[] = {N(@"Plain"), N(@"The Operating Style's"), N(@"Accent Colour"), N(@"Green"), N(@"Amber"), N(@"Blue")};
    int colourNow = aidsChoice(settings::aidsColour.text(), kAidsColours, 0);
    for (int i = 0; i < 6; ++i) {
        NSMenuItem *c = choice(look, T(kColours[i]), colourNow == i, keep(settings::aidsColour.key(), kAidsColours[(size_t)i]));
        c.indentationLevel = 1;
        if (i == 1) c.toolTip = T(@"Social purple, Chasing orange, Contest red, Portable green, as in the Map's toolbar");
    }

    if (style == adif::styles::OperatingStyle::Portable) {  // the field's own switches, said here too
        [menu addItem:NSMenuItem.separatorItem];
        choice(menu, T(@"Night Mode (red, for your night vision)"), ADIFNightMode(), ^{
            ADIFSetNightMode(!ADIFNightMode());
            aidsAfresh();
        });
        choice(menu, T(@"Offline Mode (nothing fetched or sent)"), ADIFOffline(), ^{
            ADIFSetOffline(!ADIFOffline());
            aidsAfresh();
        });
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
