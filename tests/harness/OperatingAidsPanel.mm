// SPDX-License-Identifier: GPL-3.0-or-later

// The Operating Aids panel's checks, on a log of its own, in each operating style: how many suggestions show, when the next ones come,
// what it says when all are dismissed; nothing changed while a call is typed.
//
// Needs:    the Map's operating styles (styleMenu, which the aids follow); alone, the Map opened and its styles' first checks.
// See also: OperatingAids.mm (the scripts, the menu's options, Prompt Style).

#import "Harness.h"
#import "Parts.h"

namespace operatingaidspanel {

using interactivemap::styleBar;
using interactivemap::styleMenu;

#pragma mark - The panel and New QSO

static NSString *const kStyles[] = {@"social", @"chasing", @"contest", @"portable"};

/// The run's own log while a part's checks run (K1ABC worked before, with notes), New QSO and the aids' panel open on it; what the
/// host had is put back after.
class Bench {
public:
    /// `more`: records after K1ABC's.
    explicit Bench(const std::string &more = "") : doc_(H.doc), path_(H.path) {
        H.doc = "aids panel\n<ADIF_VER:5>3.1.7\n<EOH>\n"
                "<CALL:5>K1ABC <QSO_DATE:8>20261001 <TIME_ON:4>1200 <BAND:3>40m <MODE:3>SSB <NAME:3>Bob <QTH:6>Boston <RST_SENT:2>59 "
                "<RST_RCVD:2>57 <NOTES:31>talked about his 3-element yagi <EOR>\n" +
                more;
        H.path = std::string(tmp.UTF8String) + "/aidspanel.adi";
        documentChanged();
        run("New QSO...");
        pump(0.3);
        qso = qsoWindow();
        panel = showPanel(@"aids", @"“Elmer” Operating Aids");
    }
    ~Bench() {
        styleMenu(@"No Style");
        [panel orderOut:nil];
        [qso orderOut:nil];
        H.doc = doc_, H.path = path_;
        documentChanged();
    }
    Bench(const Bench &) = delete;
    Bench &operator=(const Bench &) = delete;

    NSView *view(NSString *ident) const { return viewWithIdentifier(panelView(panel), ident); }
    std::string text(NSString *ident) const {
        NSControl *c = (NSControl *)view(ident);
        return std::string((c ? c.stringValue : @"").UTF8String);
    }
    /// The panel's lines (aids.row.N), " | " between.
    std::string rows() const {
        std::string all;
        for (int k = 0; k < kRows; ++k)
            if (NSTextField *row = (NSTextField *)view([NSString stringWithFormat:@"aids.row.%d", k]))
                all += std::string(all.empty() ? "" : " | ") + row.stringValue.UTF8String;
        return all;
    }
    /// The suggestions' texts (the rows with a Skip), in order.
    std::vector<std::string> suggestions() const {
        std::vector<std::string> out;
        for (int k = 0; k < kRows; ++k)
            if (view([NSString stringWithFormat:@"aids.skip.%d", k])) out.push_back(text([NSString stringWithFormat:@"aids.row.%d", k]));
        return out;
    }
    /// The aids' menu's submenu of that title.
    NSMenu *submenu(NSString *title) const { return [view(@"aids").menu itemWithTitle:title].submenu; }
    /// An item of one of the menu's submenus chosen (nil: of the menu itself).
    bool choose(NSString *submenuTitle, NSString *item) const {
        NSMenu *m = submenuTitle ? submenu(submenuTitle) : view(@"aids").menu;
        NSInteger at = [m indexOfItemWithTitle:item];
        if (at < 0) return false;
        [m performActionForItemAtIndex:at];
        pump(0.1);
        return true;
    }
    /// Whether the aids are for `call` (Before names it, in every style).
    bool isFor(NSString *call) const { return rows().find(std::string("with ") + call.UTF8String) != std::string::npos; }
    /// A call put in New QSO's CALL at once (as pasted), and waited for until the aids are for it.
    bool enterCall(NSString *call) const {
        NSTextField *field = qsoControl(qso, @"CALL");
        field.stringValue = call;
        [[NSNotificationCenter defaultCenter] postNotificationName:NSControlTextDidChangeNotification object:field];
        return waitUntil([&] { return isFor(call); });
    }
    /// A key typed in CALL, which takes the keyboard first (its call selected, so the first key replaces it).
    void typeInCall(NSString *key) const {
        NSTextField *field = qsoControl(qso, @"CALL");
        if (!field.currentEditor) [field.window makeFirstResponder:field];
        [(NSTextView *)field.currentEditor insertText:key replacementRange:NSMakeRange(NSNotFound, 0)];
    }
    /// The button for `action` ("skip", "dismiss", "restore") in the first row that has `with` (a suggestion's: "skip"; nil: the same),
    /// or the `nth` such row after it; nil none.
    NSButton *button(NSString *action, NSString *with = nil, int nth = 0) const {
        for (int k = 0; k < kRows; ++k)
            if (view([NSString stringWithFormat:@"aids.%@.%d", with ?: action, k]) && nth-- == 0)
                return (NSButton *)view([NSString stringWithFormat:@"aids.%@.%d", action, k]);
        return nil;
    }
    static void press(NSButton *button) {
        [button performClick:nil];
        pump(0.05);
    }

    NSWindow *qso = nil, *panel = nil;

private:
    static constexpr int kRows = 40;
    static void documentChanged() {
        notify(NPPN_BUFFERACTIVATED);
        notify(SCN_MODIFIED, 0, 0, SC_MOD_INSERTTEXT);
        pump(0.3);
    }
    std::string doc_, path_;
};

#pragma mark - Suggestions

void suggestions() {
    if (!styleBar) return;
    std::string noted;  // 180 bytes of Japanese: a letter is three
    for (int k = 0; k < 6; ++k) noted += "アンテナは三エレ八木";
    Bench b("<CALL:6>JA1ABC <QSO_DATE:8>20261002 <TIME_ON:4>1200 <BAND:3>20m <MODE:2>CW <STATION_CALLSIGN:4>KW9D <NOTES:" +
            std::to_string(noted.size()) + ">" + noted + " <EOR>\n");
    CHECK(b.qso && b.panel && b.panel.visible, "the aids' panel and New QSO open");
    {  // As many as the menu says, in every style
        std::string counts, items;
        for (NSString *style : kStyles) {
            styleMenu(style);
            b.enterCall([NSString stringWithFormat:@"N0%@", [style substringToIndex:3].uppercaseString]);
            if (items.empty())
                for (NSMenuItem *item in b.submenu(@"Suggestions at once").itemArray) items += std::string(items.empty() ? "" : ", ") + item.title.UTF8String;
            for (NSString *number in @[ @"1", @"3", @"2" ]) {
                b.choose(@"Suggestions at once", number);
                counts += std::to_string(b.suggestions().size());
            }
            counts += " ";
        }
        CHECK(counts == "132 132 132 132 " && items == "Off, 1, 2, 3",
              "Suggestions at once (%s): 1, 3 and 2 show one, three and two in Social, Chasing, Contest and Portable (%s)", items.c_str(),
              counts.c_str());
    }
    auto joined = [](const std::vector<std::string> &lines) {
        std::string all;
        for (const std::string &line : lines) all += (all.empty() ? "" : " | ") + line;
        return all;
    };
    styleMenu(@"chasing");
    {  // Each new call brings the next suggestions; Skip on the second changes that one alone
        b.enterCall(@"W1AW");
        std::vector<std::string> first = b.suggestions();
        b.enterCall(@"K1JT");
        std::vector<std::string> second = b.suggestions();
        b.press(b.button(@"skip", nil, 1));
        std::vector<std::string> skipped = b.suggestions();
        bool two = first.size() == 2 && second.size() == 2 && skipped.size() == 2;
        CHECK(two && std::find(second.begin(), second.end(), first[0]) == second.end() && std::find(second.begin(), second.end(), first[1]) == second.end(),
              "New suggestions: the next call's are new (W1AW: %s; K1JT: %s)", joined(first).c_str(), joined(second).c_str());
        CHECK(two && skipped[0] == second[0] && skipped[1] != second[1] && skipped[1] != first[0] && skipped[1] != first[1],
              "Skip on the second suggestion: another in its place, the first as it was (%s)", joined(skipped).c_str());
    }
    {  // A call typed key by key: nothing in the panel changes until it settles: here when CALL is left, before the lookup (0.6 s)
        bool still = true, left = false;
        std::string changed;
        const std::string before = b.rows();
        for (NSString *key in @[ @"N", @"0", @"A", @"X" ]) {
            b.typeInCall(key);
            pump(0.25);  // past the form's check, 0.15 s after a key
            if (b.rows() != before) still = false, changed = changed.empty() ? b.rows() : changed;
        }
        NSDate *from = [NSDate date];
        b.typeInCall(@"Y");
        [b.qso makeFirstResponder:qsoControl(b.qso, @"NAME")];
        left = waitUntil([&] { return b.isFor(@"N0AXY"); }, 5);
        const double took = -from.timeIntervalSinceNow;
        CHECK(still && left && took < 0.6, "A call typed key by key: the panel as it was (%s%s), then for N0AXY %.2f s after CALL was left",
              still ? "unchanged" : "changed: ", changed.c_str(), took);
        // and when CALL isn't left: once the lookup has it
        b.typeInCall(@"A");
        b.typeInCall(@"A");
        pump(0.25);
        bool waiting = b.isFor(@"N0AXY");
        CHECK(waiting && waitUntil([&] { return b.isFor(@"AA"); }, 5), "A call typed and not left: the panel follows once it is looked up (%s)",
              b.rows().c_str());
    }
    {  // All dismissed: the panel says so for every call, and brings them back
        for (int k = 0; k < 20 && !b.suggestions().empty(); ++k) b.press(b.button(@"dismiss", @"skip"));
        const std::string line = "No suggestions left: you have dismissed them all";
        bool said = b.suggestions().empty() && b.rows().find(line) != std::string::npos;
        b.enterCall(@"W9XY");
        bool stillSaid = b.rows().find(line) != std::string::npos;
        NSString *spoken = b.button(@"restore").accessibilityLabel ?: @"";
        b.press(b.button(@"restore"));
        CHECK(said && stillSaid && [spoken isEqualToString:@"Bring Back Dismissed Suggestions"] && iniValue("aidsDismissed").empty() &&
                  b.suggestions().size() == 2 && b.rows().find(line) == std::string::npos,
              "Every suggestion dismissed: a line says so, for the next call too, with Bring Back (VoiceOver: %s), which brings them back (%s)",
              spoken.UTF8String, joined(b.suggestions()).c_str());
    }
    {  // Your notes from earlier QSOs, cut to a line's length between letters
        b.enterCall(@"JA1ABC");
        const std::string lines = b.rows();
        CHECK(lines.find("Your notes then: " + noted.substr(0, 52 * 3) + "…") != std::string::npos,
              "Long notes in Japanese: cut after a whole letter (%s)", lines.c_str());
    }
}

}  // namespace operatingaidspanel
