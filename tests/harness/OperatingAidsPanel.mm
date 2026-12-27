// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The Operating Aids panel's checks, on a log of the run's own, in each activity: how many suggestions show, when the next ones
// come, what it says when all are dismissed; nothing changed while a call is typed. Its blocks at each height, in each look and in a
// console frame; the scripts as steps; the reference; what is going on choosing the activity; an activation's count and a contest's
// exchange in Now.
//
// Needs:    for the activities, the Map's spots (InteractiveMap.spots: 1A0KM spotted). Each other part chooses its activity itself
//           (operatingaids::activity) and gives it back.
// Never:    the general pasteboard: a copied script goes to the run's own (gClipboard).
// See:      OperatingAids.mm (the scripts, the menu's options, Prompt Style); adif_tests' testAidsBlocks (the same choices, in the core).

#import "Harness.h"
#import "Parts.h"

namespace operatingaidspanel {

using interactivemap::mapw;
using interactivemap::setBox;
using interactivemap::wfBar;
using operatingaids::activity;

#pragma mark - The panel and New QSO

static NSString *const kActivities[] = {@"everyday", @"hunting", @"activating"};

/// The run's own log while a part's checks run (K1ABC worked before, with notes), New QSO and the aids' panel open on it; what the
/// host had is put back after.
class Bench {
public:
    /// `more`: records after K1ABC's.
    explicit Bench(const std::string &more = "") : doc_(H.doc), path_(H.path) {
        H.doc = "aids panel\n<ADIF_VER:5>3.1.7\n<EOH>\n"
                "<CALL:5>K1ABC <QSO_DATE:8>20261001 <TIME_ON:4>1200 <BAND:3>40m <MODE:3>SSB <NAME:3>Bob <QTH:6>Boston <RST_SENT:2>59 "
                "<RST_RCVD:2>57 <STATION_CALLSIGN:4>KW9D <NOTES:31>talked about his 3-element yagi <EOR>\n" +
                more;
        H.path = std::string(tmp.UTF8String) + "/aidspanel.adi";
        documentChanged();
        run("New QSO...");
        pump(0.3);
        qso = qsoWindow();
        panel = showPanel(@"aids", @"“Elmer” Operating Aids");
        high(440);  // every block has room
    }
    ~Bench() {
        activity(nil);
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
    /// The panel's height, its visible area `points` high; waited for until the aids are the ones for it.
    void high(CGFloat points) const {
        NSRect f = panel.frame;
        f.size.height += points - NSHeight(panelView(panel).bounds);
        [panel setFrame:f display:YES];
        settle();
    }
    /// New QSO and the panel in windows of their own again, after a command that opened the console with them.
    void outOfConsole() {
        if (NSWindow *console = windowIdentified(@"console.window"); console.visible) [console performClose:nil];
        pump(0.2);
        run("New QSO...");
        pump(0.3);
        qso = qsoWindow();
        panel = showPanel(@"aids", @"“Elmer” Operating Aids");
        high(400);
    }
    void settle() const {
        [panelView(panel) layoutSubtreeIfNeeded];
        pump(0.1);
        [panelView(panel) layoutSubtreeIfNeeded];
    }
    /// The blocks, in order, by their identifiers' ends, and what the header says waits: "now send before, 2 suggestions wait".
    std::string blocks() const {
        std::string all;
        for (NSView *v in ((NSStackView *)view(@"aids")).arrangedSubviews)
            if ([v.identifier hasPrefix:@"aids.block."])
                all += (all.empty() ? "" : " ") + std::string([v.identifier substringFromIndex:11].UTF8String);
        const std::string waiting = text(@"aids.waiting");
        return all + (waiting.empty() ? "" : ", " + waiting);
    }
    /// The steps' names in order, the open one in brackets: "[CQ] Reply".
    std::string steps() const {
        std::string all;
        for (int k = 0; k < kRows; ++k) {
            const std::string open = text([NSString stringWithFormat:@"aids.name.%d", k]);
            NSButton *closed = (NSButton *)view([NSString stringWithFormat:@"aids.step.%d", k]);
            if (open.empty() && !closed) continue;
            all += (all.empty() ? "" : " / ") + (closed ? std::string(closed.title.UTF8String) : "[" + open + "]");
        }
        return all;
    }
    /// The first line with that control, from line `from`; -1 none.
    int line(NSString *what, int from = 0) const {
        for (int k = from; k < kRows; ++k)
            if (view([NSString stringWithFormat:@"aids.%@.%d", what, k])) return k;
        return -1;
    }
    template <class V = NSButton>
    V *at(NSString *what, int line) const {
        return (V *)view([NSString stringWithFormat:@"aids.%@.%d", what, line]);
    }
    /// A New QSO field filled, as typed.
    void fill(NSString *name, NSString *value) const {
        NSControl *c = qsoControl(qso, name);
        c.stringValue = value;
        if (c) [[NSNotificationCenter defaultCenter] postNotificationName:NSControlTextDidChangeNotification object:c];
        pump(0.3);
    }
    /// No call in New QSO, and the aids for none.
    bool noCall() const {
        fill(@"CALL", @"");
        return waitUntil([&] { return rows().find("with ") == std::string::npos; }, 5);
    }
    /// The suggestions' texts (the rows with a Skip), in order.
    std::vector<std::string> suggestions() const {
        std::vector<std::string> out;
        for (int k = 0; k < kRows; ++k)
            if (view([NSString stringWithFormat:@"aids.skip.%d", k])) out.push_back(text([NSString stringWithFormat:@"aids.row.%d", k]));
        return out;
    }
    /// The suggestions the header says wait: its tooltip's list; none when it says nothing.
    std::vector<std::string> waiting() const {
        std::vector<std::string> out;
        NSArray<NSString *> *lines = [view(@"aids.waiting").toolTip componentsSeparatedByString:@"\n• "];
        for (NSUInteger k = 1; k < lines.count; ++k) out.push_back(lines[k].UTF8String);
        return out;
    }
    /// The aids' menu's submenu of that title (Scripts' Mode too).
    NSMenu *submenu(NSString *title) const {
        NSMenu *menu = view(@"aids").menu;
        return [menu itemWithTitle:title].submenu ?: [[menu itemWithTitle:@"Scripts"].submenu itemWithTitle:title].submenu;
    }
    /// An item of one of the menu's submenus chosen (nil: of the menu itself).
    bool choose(NSString *submenuTitle, NSString *item) const {
        NSMenu *m = submenuTitle ? submenu(submenuTitle) : view(@"aids").menu;
        NSInteger at = [m indexOfItemWithTitle:item];
        if (at < 0) return false;
        [m performActionForItemAtIndex:at];
        pump(0.1);
        return true;
    }
    /// Whether the aids are for `call` (Before names it, in every activity).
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
    static constexpr int kRows = 80;
    static void documentChanged() {
        notify(NPPN_BUFFERACTIVATED);
        notify(SCN_MODIFIED, 0, 0, SC_MOD_INSERTTEXT);
        pump(0.3);
    }

private:
    std::string doc_, path_;
};

#pragma mark - Suggestions

static std::string joined(const std::vector<std::string> &lines) {
    std::string all;
    for (const std::string &line : lines) all += (all.empty() ? "" : " | ") + line;
    return all;
}

void suggestions() {
    std::string noted;  // 180 bytes of Japanese: a letter is three
    for (int k = 0; k < 6; ++k) noted += "アンテナは三エレ八木";
    Bench b("<CALL:6>JA1ABC <QSO_DATE:8>20261002 <TIME_ON:4>1200 <BAND:3>20m <MODE:2>CW <STATION_CALLSIGN:4>KW9D <NOTES:" +
            std::to_string(noted.size()) + ">" + noted + " <EOR>\n");
    CHECK(b.qso && b.panel && b.panel.visible, "the aids' panel and New QSO open");
    {  // As many as the menu says, in every activity
        std::string counts, items;
        for (NSString *each : kActivities) {
            activity(each);
            b.enterCall([NSString stringWithFormat:@"N0%@", [each substringToIndex:3].uppercaseString]);
            if (items.empty())
                for (NSMenuItem *item in b.submenu(@"Suggestions at once").itemArray)
                    items += std::string(items.empty() ? "" : ", ") + item.title.UTF8String;
            for (NSString *number in @[ @"1", @"3", @"2" ]) {
                b.choose(@"Suggestions at once", number);
                counts += std::to_string(b.suggestions().size());
            }
            counts += " ";
        }
        CHECK(counts == "132 132 132 " && items == "Off, 1, 2, 3",
              "Suggestions at once (%s): 1, 3 and 2 show one, three and two in Everyday, Hunting and Activating (%s)", items.c_str(),
              counts.c_str());
    }
    activity(@"hunting");
    {  // Each new call brings the next suggestions; Skip on the second changes that one alone
        b.enterCall(@"W1AW");
        std::vector<std::string> first = b.suggestions();
        b.enterCall(@"K1JT");
        std::vector<std::string> second = b.suggestions();
        b.press(b.button(@"skip", nil, 1));
        std::vector<std::string> skipped = b.suggestions();
        bool two = first.size() == 2 && second.size() == 2 && skipped.size() == 2;
        CHECK(two && std::find(second.begin(), second.end(), first[0]) == second.end() &&
                  std::find(second.begin(), second.end(), first[1]) == second.end(),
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
        {  // another text field's edit ended meanwhile, not one of New QSO's: the call is still being typed, the panel as it was
            NSTextField *elsewhere = [NSTextField textFieldWithString:@"elsewhere"];
            [NSNotificationCenter.defaultCenter postNotificationName:NSControlTextDidEndEditingNotification object:elsewhere];
            pump(0.2);  // past the form's check, before the lookup's pause
            const std::string after = b.rows();
            CHECK(after == before, "A call being typed: another text field's edit ending leaves the panel as it was (%s)",
                  after == before ? "so" : after.c_str());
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

#pragma mark - The blocks

void blocks() {
    Bench b;
    b.choose(@"Mode", @"CW");
    const CGFloat heights[] = {100, 200, 400};
    {  // Which blocks show, and how much of each, at a height from each of the three, with a contact in hand and without one
        const struct {
            NSString *activity;
            bool contact;
            const char *at[3];  // the blocks, and what the header says waits (before a contact there may be one suggestion, or none)
            int scripts;        // at least so many steps over 320
        } wanted[] = {
            {@"everyday", true, {"before send, 2 suggestions wait", "before send, 2 suggestions wait", "before send might"}, 4},
            {@"everyday", false, {"send, 1 suggestion waits", "send reference, 1 suggestion waits", "send might reference"}, 2},
            {@"hunting", true, {"now send, 2 suggestions wait", "now send before, 2 suggestions wait", "now send before might"}, 2},
            {@"hunting", false, {"now", "now reference", "now reference"}, 0},
            {@"activating", true, {"now send, 2 suggestions wait", "now send before, 2 suggestions wait", "now send before might"}, 4},
            {@"activating",
             false,
             {"now send, 2 suggestions wait", "now send reference, 2 suggestions wait", "now send might reference"},
             2},
        };
        std::string wrong;
        int shown = 0, overlapping = 0;
        for (const auto &w : wanted) {
            activity(w.activity);
            w.contact ? b.enterCall(@"K1ABC") : b.noCall();
            for (int i = 0; i < 3; ++i) {
                b.high(heights[i]);
                ++shown, overlapping += overlaps(panelView(b.panel));
                // the steps: the open one alone; one more; every one. Over 320 the suggestions themselves, and the headings
                int open = 0, closed = 0, headings = 0;
                for (int k = 0; k < Bench::kRows; ++k) open += b.at(@"copy", k) != nil, closed += b.at(@"step", k) != nil;
                for (NSString *block in @[ @"now", @"send", @"might", @"reference" ])
                    headings += b.view([@"aids.heading." stringByAppendingString:block]) != nil;
                const bool steps = !w.scripts ? !open && !closed
                                              : open == 1 && (i == 0 ? closed == 0 : i == 1 ? closed == 1 : closed + 1 >= w.scripts);
                const bool might = b.suggestions().empty() == !(i == 2 && std::string(w.at[2]).find("might") != std::string::npos);
                if (b.blocks() != w.at[i] || !steps || !might || (headings > 0) != (i == 2))
                    wrong += std::string(wrong.empty() ? "" : "; ") + w.activity.UTF8String + (w.contact ? " at " : ", no contact, at ") +
                             std::to_string((int)heights[i]) + ": " + b.blocks() + " (" + w.at[i] + "), " + std::to_string(open) + " open and " +
                             std::to_string(closed) + " closed steps, " + std::to_string(b.suggestions().size()) + " suggestions, " +
                             std::to_string(headings) + " headings";
            }
        }
        CHECK(shown == 18 && wrong.empty() && overlapping == 0,
              "The blocks in each activity, with a contact and without, 100, 200 and 400 points high: the ones the design says, the next "
              "step alone, one more, then every step (%d, %d overlaps%s%s)",
              shown, overlapping, wrong.empty() ? "" : ": ", wrong.c_str());

        // Suggestions at once: Off. The suggestions alone go, none shown or counted; every other block as it is with them, its lines the
        // same, and the title
        auto others = [&] {  // the lines of every block but the suggestions'
            NSView *might = b.view(@"aids.block.might");
            std::string all;
            for (int k = 0; k < Bench::kRows; ++k)
                if (NSView *row = b.view([NSString stringWithFormat:@"aids.row.%d", k]); row && !(might && [row isDescendantOf:might]))
                    all += std::string(all.empty() ? "" : " | ") + ((NSTextField *)row).stringValue.UTF8String;
            return all;
        };
        std::string off;
        for (const auto &w : wanted) {
            activity(w.activity);
            w.contact ? b.enterCall(@"K1ABC") : b.noCall();
            std::string with[3];
            for (int i = 0; i < 3; ++i) b.high(heights[i]), with[i] = others();
            b.choose(@"Suggestions at once", @"Off");
            for (int i = 0; i < 3; ++i) {
                b.high(heights[i]);
                std::string blocks = w.at[i];  // as with them, less their block and their count
                blocks = blocks.substr(0, blocks.find(", "));
                if (size_t at = blocks.find(" might"); at != std::string::npos) blocks.erase(at, 6);
                const std::string lines = others();
                if (b.blocks() != blocks || !b.suggestions().empty() || lines != with[i] || b.text(@"aids.title") != "Operating Aids" ||
                    !b.view(@"aids.empty").hidden)
                    off += std::string(off.empty() ? "" : "; ") + w.activity.UTF8String + (w.contact ? " at " : ", no contact, at ") +
                           std::to_string((int)heights[i]) + ": " + b.blocks() + " (" + blocks + "), " + std::to_string(b.suggestions().size()) +
                           " suggestions, " + (lines == with[i] ? "the same lines" : "the lines " + lines) + ", titled " + b.text(@"aids.title");
            }
            b.choose(@"Suggestions at once", @"2");
        }
        CHECK(off.empty(),
              "Suggestions at once: Off, in each activity with a contact and without, 100, 200 and 400 points high: no suggestion shown or "
              "counted, every other block and line as with them, the title as ever%s%s",
              off.empty() ? "" : ": ", off.c_str());
    }
    {  // The header's count: how many wait in a panel too short for them, with what they are in its tooltip; as many as the menu says
        activity(@"everyday");
        b.enterCall(@"K1ABC");
        b.high(400);
        const std::vector<std::string> two = b.suggestions();
        b.high(200);
        const std::string said = b.text(@"aids.waiting");
        NSString *list = b.view(@"aids.waiting").toolTip ?: @"";
        const bool listed = two.size() == 2 && [list containsString:@(two[0].c_str())] && [list containsString:@(two[1].c_str())];
        b.choose(@"Suggestions at once", @"1");
        const std::string one = b.text(@"aids.waiting");
        b.choose(@"Suggestions at once", @"3");
        const std::string three = b.text(@"aids.waiting");
        b.choose(@"Suggestions at once", @"2");
        b.high(400);
        CHECK(said == "2 suggestions wait" && listed && one == "1 suggestion waits" && three == "3 suggestions wait" && b.suggestions() == two &&
                  !b.view(@"aids.waiting"),
              "Too short for the suggestions: the header says how many wait (%s; %s; %s), its tooltip which; taller, the same ones (%s)",
              one.c_str(), said.c_str(), three.c_str(), list.UTF8String);
    }
    {  // Too short for them while the contact changes: those counted and listed are the contact in hand's, and the same ones once it is
       // taller; with none again, those for before a contact
        activity(@"everyday");
        std::string wrong;
        auto expect = [&](bool right, const std::string &where) {
            if (!right) wrong += "; " + where + ": " + b.text(@"aids.waiting") + ", " + joined(b.waiting()) + " / " + joined(b.suggestions());
        };
        for (NSString *timing in @[ @"At natural pauses (a new call, a QSO logged)", @"Only when I press Skip" ])
            for (CGFloat height : {100.0, 200.0}) {
                const std::string where = std::to_string((int)height) + " points, " + timing.UTF8String;
                b.choose(@"New suggestions", timing);
                b.high(400);
                b.noCall();
                const std::vector<std::string> before = b.suggestions();  // "Listen first, then ask if the frequency is in use"
                b.high(height);
                b.enterCall(@"K1ABC");
                const std::vector<std::string> told = b.waiting();
                expect(before.size() == 1 && told.size() == 2 && std::find(told.begin(), told.end(), before[0]) == told.end() &&
                           b.text(@"aids.waiting") == "2 suggestions wait",
                       "K1ABC entered at " + where);
                b.high(400);
                expect(told.size() == 2 && b.suggestions() == told, "K1ABC, taller from " + where);
                b.high(height);
                b.noCall();
                expect(b.waiting() == before && b.text(@"aids.waiting") == "1 suggestion waits", "cleared at " + where);
                b.high(400);
                expect(b.suggestions() == before, "cleared, taller from " + where);
            }
        b.choose(@"New suggestions", @"At natural pauses (a new call, a QSO logged)");
        CHECK(wrong.empty(), "A contact entered and cleared 100 and 200 points high: the suggestions counted, listed and shown are its own%s",
              wrong.c_str());
    }
    {  // Off, then on again: while off, the panel for the contact in hand, and for it entered again meanwhile, with no suggestion; on
       // again, that contact's suggestions, chosen afresh, never those for before a contact. When only Skip brings new ones, the very ones
       // it had
        activity(@"everyday");
        std::string wrong;
        for (NSString *timing in @[ @"Only when I press Skip", @"At natural pauses (a new call, a QSO logged)" ])
            for (CGFloat height : {400.0, 200.0}) {
                auto listed = [&] { return height > 320 ? b.suggestions() : b.waiting(); };  // shown, or counted with what they are
                const bool onSkip = [timing hasPrefix:@"Only"];
                b.choose(@"New suggestions", timing);
                b.high(height);
                b.noCall();
                const std::vector<std::string> before = listed();
                b.enterCall(@"K1ABC");
                const std::vector<std::string> its = listed();
                b.choose(@"Suggestions at once", @"Off");
                const bool kept = b.isFor(@"K1ABC") && b.suggestions().empty() && b.waiting().empty();
                b.noCall();
                const bool entered = b.enterCall(@"K1ABC") && b.suggestions().empty() && b.waiting().empty();
                b.choose(@"Suggestions at once", @"2");
                const std::vector<std::string> back = listed();
                bool theirs = back.size() == 2 && its.size() == 2 && !before.empty() && (!onSkip || back == its);
                for (const std::string &s : back) theirs = theirs && std::find(before.begin(), before.end(), s) == before.end();
                if (!kept || !entered || !theirs)
                    wrong += "; " + std::to_string((int)height) + " points, " + timing.UTF8String + ": " + (kept ? "" : "not for K1ABC once off, ") +
                             (entered ? "" : "not for it entered again, ") + "then " + joined(back) + " (it had " + joined(its) +
                             "; before a contact, " + joined(before) + ")";
            }
        b.choose(@"New suggestions", @"At natural pauses (a new call, a QSO logged)");
        b.high(400);
        CHECK(wrong.empty(),
              "Suggestions at once: Off, then 2 again, 400 and 200 points high, at pauses and only on Skip: while off, the panel for K1ABC with "
              "no suggestion, entered again too; on again, K1ABC's suggestions, not those for before a contact (on Skip, the ones it had)%s",
              wrong.c_str());
    }
    {  // and what New QSO covers meanwhile isn't counted: NAME and QTH filled; a QSO logged there, the next contact's. Only on Skip, so
       // that Exchange names, put first, is first for the next call too (at pauses, seen, it would move on)
        const std::string names = "Exchange names and QTH: give yours, and ask theirs";
        b.choose(@"New suggestions", @"Only when I press Skip");
        b.enterCall(@"W1AW");
        for (int k = 0; k < 20 && !b.suggestions().empty() && b.suggestions()[0] != names; ++k) b.press(b.button(@"skip"));
        b.high(200);
        b.enterCall(@"N0AX");
        const std::string told = joined(b.waiting());
        b.fill(@"NAME", @"Ann"), b.fill(@"QTH", @"Ely");
        const std::string filled = joined(b.waiting());
        b.fill(@"BAND", @"40m"), b.fill(@"MODE", @"CW");
        [findButton(b.qso.contentView, @"Log QSO") performClick:nil];
        const bool logged = waitUntil([&] { return H.doc.find("N0AX") != std::string::npos && b.rows().find("with ") == std::string::npos; }, 5);
        const std::string next = joined(b.waiting());
        b.fill(@"BAND", @""), b.fill(@"MODE", @"");
        b.high(400);
        const std::string taller = joined(b.suggestions());
        b.choose(@"New suggestions", @"At natural pauses (a new call, a QSO logged)");
        CHECK(told.find(names) == 0 && !filled.empty() && filled.find(names) == std::string::npos && logged &&
                  next.find("Listen first") == 0 && taller == next,
              "200 points high, NAME and QTH filled: no longer counted (%s; then %s); N0AX logged: those for before a contact (%s; taller: %s)",
              told.c_str(), filled.c_str(), next.c_str(), taller.c_str());
    }
    {  // A short panel: all of it in sight at each text size, in each look
        std::string cut;
        for (NSString *each : kActivities) {
            activity(each);
            b.enterCall(@"K1ABC");
            b.high(100);
            for (NSString *look in @[ @"List", @"Cards", @"Status Display" ])
                for (NSString *size in @[ @"Small", @"Medium", @"Large" ]) {
                    b.choose(@"Prompt Style", look);
                    b.choose(@"Text Size", size);
                    b.settle();
                    const CGFloat all = NSHeight(b.view(@"aids").enclosingScrollView.documentView.frame);
                    if (all > 100.5 || overlaps(panelView(b.panel)))
                        cut += std::string("; ") + each.UTF8String + ", " + look.UTF8String + ", " + size.UTF8String + ": " +
                               std::to_string((int)all);
                }
        }
        CHECK(cut.empty(), "100 points high, each activity in each look and text size: its lines all in sight%s", cut.c_str());
    }
    {  // The three looks hold the same blocks at each height; what they say to VoiceOver is the same too
        auto spoken = [&]() {  // each block a group by its name
            std::string all;
            for (NSView *v in ((NSStackView *)b.view(@"aids")).arrangedSubviews)
                if ([v.identifier hasPrefix:@"aids.block."] && v.accessibilityElement &&
                    [v.accessibilityRole isEqualToString:NSAccessibilityGroupRole])
                    all += std::string(all.empty() ? "" : ", ") + v.accessibilityLabel.UTF8String;
            return all;
        };
        std::string differ, named;
        for (NSString *each in @[ @"everyday", @"activating" ]) {
            activity(each);
            b.enterCall(@"K1ABC");
            for (CGFloat height : heights) {
                b.high(height);
                std::string list;
                for (NSString *look in @[ @"List", @"Cards", @"Status Display" ]) {
                    b.choose(@"Prompt Style", look);
                    b.settle();
                    const std::string now = b.blocks() + " | " + spoken() + " | " + b.rows();
                    if (list.empty()) list = now;
                    if (now != list)
                        differ += std::string("; ") + each.UTF8String + ", " + look.UTF8String + " " + std::to_string((int)height);
                }
                named = spoken();
            }
        }
        b.choose(@"Text Size", @"Small");
        b.choose(@"Prompt Style", @"List");
        CHECK(differ.empty() && named == "Now, Send next, Before, You might",
              "List, Cards and Status Display: the same blocks and lines at each height%s; each block a group to VoiceOver, by its name (%s)",
              differ.c_str(), named.c_str());
    }
    b.choose(@"Mode", [b.submenu(@"Mode") itemAtIndex:0].title);
}

#pragma mark - The steps

void steps() {
    Bench b;
    activity(@"everyday");
    b.choose(@"Mode", @"CW");
    b.enterCall(@"K1ABC");
    auto nameOf = [&](int nth) {  // the nth step's name
        std::string all = b.steps();
        for (; nth > 0 && all.find(" / ") != std::string::npos; --nth) all = all.substr(all.find(" / ") + 3);
        all = all.substr(0, all.find(" / "));
        return all.size() > 2 && all[0] == '[' ? all.substr(1, all.size() - 2) : all;
    };
    auto openIs = [&](int nth) { return b.steps().find("[" + nameOf(nth) + "]") != std::string::npos; };
    const std::string atFirst = b.steps(), third = nameOf(2), fourth = nameOf(3);
    const int from = b.line(@"name");
    {  // A closed step opened by a click on it; the one that was open closed
        const bool first = openIs(0);
        NSString *said = b.at(@"step", from + 2).accessibilityLabel ?: @"";
        Bench::press(b.at(@"step", from + 2));
        NSView *box = b.at<NSView>(@"row", from + 2);
        while (box && ![NSStringFromClass(box.class) isEqualToString:@"ADIFAidScriptBox"]) box = box.superview;
        CHECK(first && openIs(2) && !openIs(0) && [said hasPrefix:@"Step 3 of "] && [said containsString:@", closed: "] &&
                  [box.accessibilityLabel hasPrefix:@"Step 3 of "] && [box.accessibilityLabel containsString:@", open: "],
              "The scripts as steps: the next one open (%s), a click on a closed one opens it (%s); VoiceOver: %s, then %s", atFirst.c_str(),
              b.steps().c_str(), said.UTF8String, box.accessibilityLabel.UTF8String);
    }
    {  // A click on the open script copies it, as written out, and the next step opens
        NSTextField *script = b.at<NSTextField>(@"row", from + 2);
        const std::string words = script.stringValue.UTF8String;
        const NSPoint in = [script convertPoint:NSMakePoint(8, NSMidY(script.bounds)) toView:nil];
        [gClipboard clearContents];
        for (NSEventType type : {NSEventTypeLeftMouseDown, NSEventTypeLeftMouseUp})
            [b.panel sendEvent:[NSEvent mouseEventWithType:type location:in modifierFlags:0 timestamp:NSProcessInfo.processInfo.systemUptime
                                              windowNumber:b.panel.windowNumber context:nil eventNumber:0 clickCount:1 pressure:1]];
        pump(0.1);
        NSString *copied = [gClipboard stringForType:NSPasteboardTypeString] ?: @"";
        NSString *said = b.at(@"step", from + 2).accessibilityLabel ?: @"";
        CHECK(!words.empty() && words == copied.UTF8String && openIs(3) && [said containsString:@", closed, copied: "],
              "A click on the open script copies it (%s), and the next step opens (%s), the copied one ticked (VoiceOver: %s)", copied.UTF8String,
              b.steps().c_str(), said.UTF8String);
    }
    {  // With the keyboard: Copy on the step that opens has it after, so Space again copies the next
        NSButton *copy = b.at(@"copy", from + 3);
        [b.panel makeFirstResponder:copy];
        Bench::press(copy);
        NSView *now = [b.panel.firstResponder isKindOfClass:NSView.class] ? (NSView *)b.panel.firstResponder : nil;
        const bool moved = [now.identifier isEqualToString:[NSString stringWithFormat:@"aids.copy.%d", from + 4]];
        // and nothing redrawn while nothing changed: the same control, at a field's change that says nothing new here
        b.fill(@"TX_PWR", @"");
        CHECK(moved && b.panel.firstResponder == now, "Copy with the keyboard: the next step's Copy has it after (%s), and keeps it",
              (now.identifier ?: @"none").UTF8String);
        [b.panel makeFirstResponder:nil];
    }
    {  // The last one copied stays open; another contact starts over; back at the first call, over again
        int last = -1;
        for (int k = 0; k < Bench::kRows; ++k)
            if (b.at(@"copy", k) || b.at(@"step", k)) last = k;
        if (NSButton *closed = b.at(@"step", last)) Bench::press(closed);
        Bench::press(b.at(@"copy", last));
        const bool stays = b.at(@"copy", last) != nil;
        b.enterCall(@"W1AW");
        bool ticked = false;
        for (int k = 0; k < Bench::kRows; ++k) ticked = ticked || [b.at(@"step", k).accessibilityLabel containsString:@"copied"];
        CHECK(stays && openIs(0) && b.line(@"step") >= 0 && !ticked,
              "The last step copied stays open; the next contact starts at the first again, none ticked (%s)", b.steps().c_str());
    }
    {  // Dismiss hides a script, its place taken by the next; the menu brings it back
        const std::string before = b.steps(), gone = nameOf(0);
        Bench::press(b.at(@"dismiss", b.line(@"name")));
        pump(0.2);
        const bool hidden = b.steps().find(gone) == std::string::npos && openIs(0) && b.line(@"step") >= 0;
        const bool offered = b.choose(@"Scripts", @(gone.c_str()));
        pump(0.2);
        CHECK(hidden && offered && b.steps().find(gone) != std::string::npos,
              "Dismiss on a step (%s: %s): the one after it in its place; the menu's Scripts brings it back (%s: %s)", gone.c_str(),
              hidden ? "gone" : "there", offered ? "offered" : "not offered", b.steps().c_str());
    }
    {  // No script for a mode whose program makes its own messages: why, in the block's place, at each height
        b.choose(@"Mode", [b.submenu(@"Mode") itemAtIndex:0].title);
        b.fill(@"MODE", @"FT8");
        std::string said;
        for (CGFloat height : {100.0, 200.0, 400.0}) {
            b.high(height);
            const bool why = b.rows().find("No scripts for FT8: its program makes its own messages") != std::string::npos;
            said += why && b.blocks().find("send") != std::string::npos ? "yes " : "no ";
        }
        b.fill(@"MODE", @"");
        CHECK(said == "yes yes yes " && b.rows().find("Scripts follow New QSO's MODE") != std::string::npos,
              "No scripts for FT8, or with no mode yet: the block says why (%s; %s)", said.c_str(), b.rows().c_str());
    }
}

#pragma mark - The reference

void reference() {
    // The station is in Barbados: Region 2, and in the country file's test edition too, which has no United States (Settings' checks
    // install it, in a whole run). It is the log's own, so no profile stands in for it.
    Bench b("<CALL:4>W1AW <QSO_DATE:8>20261002 <TIME_ON:4>1200 <BAND:3>40m <MODE:2>CW <STATION_CALLSIGN:5>8P6AB <EOR>\n");
    NSPopUpButton *station = (NSPopUpButton *)viewWithIdentifier(panelView(b.qso), @"qso.station");
    auto use = [&](NSInteger profile) {
        [station selectItemAtIndex:profile];
        [station sendAction:station.action to:station.target];
        pump(0.1);
    };
    const NSInteger profileWas = station.indexOfSelectedItem;
    use(0);
    activity(@"everyday");
    b.fill(@"BAND", @"40m");
    b.noCall();
    auto entries = [&](NSString *first) {  // how many lines of a table, and the text beside `first`
        std::pair<int, std::string> found{0, ""};
        for (int k = 0; k < Bench::kRows; ++k)
            if (NSTextField *t = b.at<NSTextField>(@"entry", k)) {
                ++found.first;
                if ([t.stringValue isEqualToString:first]) found.second = b.text([NSString stringWithFormat:@"aids.row.%d", k]);
            }
        return found;
    };
    auto part = [&](NSString *starts) {
        for (int k = 0; k < Bench::kRows; ++k)
            if (NSButton *p = b.at(@"part", k); [p.title hasPrefix:starts]) return p;
        return (NSButton *)nil;
    };
    NSButton *plan = part(@"Band plan"), *codes = part(@"Q-codes");
    const auto cw = entries(@"7.000–7.025");
    NSString *title = [plan.title copy] ?: @"";
    CHECK(b.blocks().find("reference") != std::string::npos && [title isEqualToString:@"Band plan: 40m, IARU Region 2"] &&
              plan.accessibilityExpanded && codes && !codes.accessibilityExpanded && cw.first > 3 && cw.second.find("CW") != std::string::npos &&
              b.rows().find("The IARU's recommendation, September 2020. Your licence's limits come first.") != std::string::npos,
          "With no contact: the band plan for 40m in 8P6AB's Region (%s: %d lines, 7.000–7.025 %s), its date, the Q-codes closed (%s)",
          title.UTF8String, cw.first, cw.second.c_str(), b.rows().c_str());
    Bench::press(part(@"Band plan"));
    const bool shut = entries(@"").first == 0;
    Bench::press(part(@"Q-codes"));
    const auto qrz = entries(@"QRZ");
    const bool opened = part(@"Q-codes").accessibilityExpanded;
    b.high(200);
    CHECK(shut && opened && qrz.first == 20 && qrz.second == "You are being called by …" && overlaps(panelView(b.panel)) == 0 &&
              entries(@"QRZ").first == 20,
          "Its parts opened and closed with a click: the band plan closed, the twenty Q-codes (QRZ: %s), 200 points high too", qrz.second.c_str());
    Bench::press(part(@"Q-codes"));
    Bench::press(part(@"Band plan"));
    // With a contact in hand: not there, until it is asked for in the menu, where there is room
    b.enterCall(@"K1ABC");
    NSString *ask = @"Show the Reference During a Contact";
    const bool offeredLow = [b.view(@"aids").menu itemWithTitle:ask].enabled;
    b.high(400);
    const bool without = b.blocks().find("reference") == std::string::npos, offered = [b.view(@"aids").menu itemWithTitle:ask].enabled;
    b.choose(nil, ask);
    const bool with = b.blocks().find("reference") != std::string::npos;
    const bool ticked = [b.view(@"aids").menu itemWithTitle:ask].state == NSControlStateValueOn;
    b.choose(nil, ask);
    CHECK(!offeredLow && without && offered && with && ticked && b.blocks().find("reference") == std::string::npos,
          "With a contact in hand: no reference; the menu shows it, over 320 points alone (%s)", b.blocks().c_str());
    b.fill(@"BAND", @"");
    b.noCall();
    CHECK(b.rows().find("No band in New QSO yet") != std::string::npos, "No band in New QSO: the band plan says so (%s)", b.rows().c_str());
    use(profileWas);
}

#pragma mark - An activation, a contest

NSWindow *startActivation() {
    run("Start Activation...");
    NSWindow *task = windowTitled(@"Start Activation");
    NSMutableArray<NSTextField *> *fields = [NSMutableArray array];
    collect(task.contentView, NSTextField.class, fields);
    for (NSTextField *f in fields)
        if ([f.placeholderString hasPrefix:@"e.g. US-7929"]) {
            f.stringValue = @"US-1234";
            [[NSNotificationCenter defaultCenter] postNotificationName:NSControlTextDidChangeNotification object:f];
        }
    NSMutableArray<NSPopUpButton *> *popups = [NSMutableArray array];
    collect(task.contentView, NSPopUpButton.class, popups);
    for (NSPopUpButton *p in popups)  // into the log open now
        if (p.numberOfItems == 2 && [[p itemAtIndex:0].title containsString:@"new log"]) {
            [p selectItemAtIndex:1];
            [p sendAction:p.action to:p.target];
        }
    [findButton(task.contentView, @"Start") performClick:nil];
    pump(0.5);
    return task;
}

void finishActivation(NSWindow *task) {
    [findButton(task.contentView, @"Finish…") performClick:nil];
    pump(0.3);
    for (NSString *t in @[ @"Check Log", @"Export Activation Logs", @"Start Activation" ]) [windowTitled(t) orderOut:nil];
}

// A contest of serial numbers started from its window; the window.
static NSWindow *startContest() {
    run("Start Contest...");
    NSWindow *task = windowTitled(@"Contest");
    NSPopUpButton *preset = (NSPopUpButton *)viewWithIdentifier(task.contentView, @"contest.preset");
    [preset selectItemWithTitle:@"Serial numbers"];
    [preset sendAction:preset.action to:preset.target];
    [findButton(task.contentView, @"Start") performClick:nil];
    pump(0.5);
    return task;
}

// The contest stopped from its window, and the window put away.
static void stopContest(NSWindow *task) {
    if (NSButton *stop = findButton(task.contentView, @"Stop")) [stop performClick:nil];
    pump(0.3);
    [task orderOut:nil];
}

#pragma mark - The activities

void activities() {
    Bench b;
    activity(nil);  // as what is going on chooses
    auto heading = [&] {  // the menu's first line: "For Everyday"
        NSMenu *m = b.view(@"aids").menu;
        return str(m.numberOfItems ? [m itemAtIndex:0].title : @"");
    };
    b.enterCall(@"K1ABC");
    const std::string everyday = heading();
    // Hunting: a station the Map has spotted, On the Air with every spot of the last 30 minutes (1A0KM's among them)
    openPanel(@"map");
    pump(0.3);
    wfBar = (NSSegmentedControl *)mapControl(@"map.workflow");
    const NSInteger workflowWas = wfBar.selectedSegment;
    wfBar.selectedSegment = 1;
    [wfBar sendAction:wfBar.action to:wfBar.target];
    NSButton *spots = (NSButton *)viewWithIdentifier(mapw.contentView, @"map.show.spots");
    const bool spotsWere = spots.state == NSControlStateValueOn;
    if (!spotsWere) setBox(spots, true);
    [(NSButton *)viewWithIdentifier(mapw.contentView, @"map.filter.clear") performClick:nil];
    if (NSPopUpButton *age = (NSPopUpButton *)viewWithIdentifier(mapw.contentView, @"map.filter.age")) {
        [age selectItemWithTitle:@"Last 30 minutes"];
        [age sendAction:age.action to:age.target];
    }
    pump(0.6);
    b.enterCall(@"1A0KM");
    const std::string spotted = heading();
    b.enterCall(@"K1ABC");
    const std::string unspotted = heading();
    if (!spotsWere) setBox(spots, false);
    wfBar.selectedSegment = workflowWas;
    [wfBar sendAction:wfBar.action to:wfBar.target];
    CHECK(everyday == "For Everyday" && spotted == "For Hunting" && unspotted == "For Everyday",
          "the activity as you operate: K1ABC, nothing going on, %s; 1A0KM, spotted on the Map, %s; K1ABC again, %s", everyday.c_str(),
          spotted.c_str(), unspotted.c_str());
    // Activating: while an activation runs, and while a contest does; Everyday again after each
    NSWindow *task = startActivation();
    b.outOfConsole();
    b.enterCall(@"K1ABC");
    const std::string activation = heading();
    finishActivation(task);
    b.enterCall(@"W1AW");
    const std::string finished = heading();
    task = startContest();
    b.outOfConsole();
    b.enterCall(@"K1ABC");
    const std::string contest = heading();
    stopContest(task);
    b.enterCall(@"W1AW");
    CHECK(activation == "For Activating" && finished == "For Everyday" && contest == "For Activating" && heading() == "For Everyday",
          "Activating while an activation runs (%s; finished, %s) and while a contest does (%s; stopped, %s)", activation.c_str(),
          finished.c_str(), contest.c_str(), heading().c_str());
}

#pragma mark - A satellite's pass

static void satelliteChecks() {
    Bench b("<CALL:5>W1SAT <QSO_DATE:8>20261002 <TIME_ON:4>1200 <BAND:3>70cm <MODE:2>FM <PROP_MODE:3>SAT <SAT_NAME:5>ARISS "
            "<STATION_CALLSIGN:4>KW9D <MY_GRIDSQUARE:6>EN52WA <EOR>\n"
            "<CALL:5>W2SAT <QSO_DATE:8>20261003 <TIME_ON:4>1200 <BAND:2>2m <MODE:2>FM <PROP_MODE:3>SAT <SAT_NAME:5>SO-50 "
            "<STATION_CALLSIGN:4>KW9D <EOR>\n"
            "<CALL:4>W3HF <QSO_DATE:8>20261004 <TIME_ON:4>1200 <BAND:3>20m <MODE:2>CW <STATION_CALLSIGN:4>KW9D <EOR>\n");
    activity(nil);  // as what is going on chooses
    auto heading = [&] {
        NSMenu *m = b.view(@"aids").menu;
        return str(m.numberOfItems ? [m itemAtIndex:0].title : @"");
    };
    auto has = [](const std::string &all, const char *part) { return all.find(part) != std::string::npos; };
    auto field = [&](NSString *name) { return str(qsoControl(b.qso, name).stringValue); };
    b.noCall();
    const std::string before = heading();

    // The ISS chosen on the Map.
    openPanel(@"map");
    pump(0.3);
    NSButton *layer = (NSButton *)viewWithIdentifier(mapw.contentView, @"map.show.satellites");
    const bool layerWas = layer.state == NSControlStateValueOn;
    if (!layerWas) setBox(layer, true);
    waitUntil([] { return ((NSSegmentedControl *)viewWithIdentifier(mapw.contentView, @"map.list.kind")).segmentCount == 8; });
    const bool chosen = interactivemap::chooseSatellite("ISS");
    waitUntil([&] { return b.rows().find("ISS") != std::string::npos; }, 5);
    const std::string rows = b.rows();
    CHECK(before == "For Everyday" && chosen && heading() == "For Satellite" && has(b.blocks(), "now send log") && (has(rows, "ISS rises in ") || has(rows, "ISS is up: ")) &&
              has(rows, "Set up: uplink 145.800 FM") && has(rows, "Your QSOs via ISS: 1 (last 2026-10-02)") && has(rows, "SAT_NAME ARISS"),
          "the ISS chosen on the Map: %s, then %s; %s; %s", before.c_str(), heading().c_str(), b.blocks().c_str(), rows.c_str());
    snapshot(b.panel, "aids-satellite");

    // Use in New QSO: every field, those without a row given one; the call typed after it kept with them.
    const int use = b.line(@"use");
    if (use >= 0) [b.at(@"use", use) performClick:nil];
    pump(0.3);
    const std::string filled = field(@"PROP_MODE") + " " + field(@"SAT_NAME") + " " + field(@"SAT_MODE") + " " + field(@"BAND") + " " +
                               field(@"BAND_RX") + " " + field(@"FREQ") + " " + field(@"FREQ_RX") + " " + field(@"MODE");
    const bool done = b.line(@"use") < 0;
    b.enterCall(@"K1ABC");
    CHECK(use >= 0 && filled == "SAT ARISS V/U 2m 70cm 145.800 437.800 FM" && done && heading() == "For Satellite" && field(@"SAT_NAME") == "ARISS",
          "Use in New QSO: %s; the button gone (%d); K1ABC typed, still %s", filled.c_str(), done, heading().c_str());

    // Another chosen on the Map: New QSO's own satellite leads while a call is there, the Map's between contacts; New QSO on the Map
    // fills the other's.
    interactivemap::chooseSatellite("RS-44");
    pump(0.3);
    const bool own = has(b.rows(), "Set up: uplink 145.800 FM");
    b.noCall();
    const bool newer = has(b.rows(), "Inverting transponder") && b.line(@"use") >= 0;
    [(NSButton *)findButton(mapw.contentView, @"New QSO") performClick:nil];
    pump(0.3);
    const std::string linear = field(@"SAT_NAME") + " " + field(@"BAND") + " " + field(@"BAND_RX") + " [" + field(@"FREQ") + "]";
    const std::string inverted = b.rows();
    CHECK(own && newer && linear == "RS-44 2m 70cm []" && has(inverted, "Inverting transponder") && has(inverted, "Yours to fill, where you were in its band"),
          "RS-44 chosen on the Map: New QSO's ISS leads with a call there (%d), RS-44 without one (%d); New QSO there fills it, its frequencies left to you: %s; %s", own, newer,
          linear.c_str(), inverted.c_str());
    if (!layerWas) setBox(layer, false);
    pump(0.3);

    // A QSO on 20 m after one by satellite: none of the satellite's fields, shown or carried from the log's last record.
    for (NSString *name in @[ @"PROP_MODE", @"SAT_NAME", @"SAT_MODE", @"BAND_RX", @"FREQ_RX", @"FREQ" ]) b.fill(name, @"");
    b.fill(@"BAND", @"20m"), b.fill(@"MODE", @"CW");
    b.enterCall(@"N0AX");
    const std::string after = heading();
    [findButton(b.qso.contentView, @"Log QSO") performClick:nil];
    const bool logged = waitUntil([] { return H.doc.find("N0AX") != std::string::npos; }, 5);
    const std::string record = logged ? H.doc.substr(H.doc.find("N0AX")) : "";
    CHECK(after == "For Everyday" && logged && !has(record, "SAT_NAME") && !has(record, "PROP_MODE") && has(record, "20m"),
          "N0AX on 20 m after a satellite QSO: %s; no satellite in its record: %s", after.c_str(), record.c_str());
    b.fill(@"BAND", @""), b.fill(@"MODE", @"");
}

void satellite() {
    satelliteChecks();
    // The Map reads the host's own log again, a moment after the bench gives it back: the next part points at its places.
    NSString *file = @(H.path.c_str()).lastPathComponent;
    waitUntil([&] { return labelContaining(mapw.contentView, file).length > 0; }, 5);
    pump(0.5);
}

#pragma mark - The aids in an activation, a contest

void activationAndContest() {
    std::string records;
    for (const char *call : {"N4AA", "W3QR", "K8MM"})
        records += std::string("<CALL:4>") + call + " <QSO_DATE:8>" + utcDate() +
                   " <TIME_ON:4>0010 <BAND:3>20m <MODE:2>CW <STATION_CALLSIGN:4>KW9D " + "<MY_SIG:4>POTA <MY_SIG_INFO:7>US-1234 <EOR>\n";
    Bench b(records);
    {  // Activating: an activation's QSOs as a number and a bar, which VoiceOver counts; its number alone in a short panel
        NSWindow *task = startActivation();
        b.outOfConsole();
        b.enterCall(@"K1ABC");
        NSView *bar = b.view(@"aids.bar.0");
        const std::string count = b.text(@"aids.row.0");
        auto fontOf = [&](int k) {
            NSAttributedString *words = b.at<NSTextField>(@"row", k).attributedStringValue;
            return words.length ? (NSFont *)[words attribute:NSFontAttributeName atIndex:0 effectiveRange:nil] : nil;
        };
        NSFont *lead = fontOf(0), *line = fontOf(1);
        const bool counted = bar && [bar.accessibilityRole isEqualToString:NSAccessibilityLevelIndicatorRole] &&
                             [bar.accessibilityValue isEqual:@3] && [bar.accessibilityMaxValue isEqual:@10] &&
                             [bar.accessibilityValueDescription isEqualToString:@"3 of 10"];
        NSString *spoken = [bar.accessibilityValueDescription copy] ?: @"";
        b.high(100);
        const std::string low = b.text(@"aids.row.0");
        CHECK(count == "US-1234 today: 3 of 10" && counted && lead.pointSize > line.pointSize && low.find(count + "  ·  ") == 0 &&
                  !b.view(@"aids.bar.0"),
              "Activating: the activation leads, larger (%s), with its bar (VoiceOver: %s); 100 points high, first of the one line (%s)",
              count.c_str(), spoken.UTF8String, low.c_str());
        finishActivation(task);
        b.high(400);
    }
    {  // Activating in a contest: a duplicate or not under its rule, then what is still to copy
        NSWindow *task = startContest();
        b.outOfConsole();
        b.noCall();
        b.fill(@"BAND", @"20m"), b.fill(@"MODE", @"CW");
        const std::string none = b.rows();
        b.enterCall(@"K1ABC");
        const std::string lead = b.text(@"aids.row.0"), asked = b.rows();
        b.fill(@"SRX", @"12");
        const std::string copied = b.rows();
        b.enterCall(@"N0NEW");
        CHECK(none.find("Copy their exchange: SRX") != std::string::npos && lead.find("Not a duplicate (") == 0 &&
                  asked.find("Still to copy: SRX") != std::string::npos && copied.find("Copied: SRX 12") != std::string::npos &&
                  copied.find("Still to copy") == std::string::npos,
              "Contest: whether K1ABC is a duplicate, and the rule (%s); what is still to copy, then what was copied (%s)", lead.c_str(),
              copied.c_str());
        stopContest(task);
        b.fill(@"BAND", @""), b.fill(@"MODE", @"");
    }
}

#pragma mark - In the console

void inConsole() {
    Bench b;
    activity(@"activating");
    b.enterCall(@"K1ABC");
    auto act = [](NSView *frame, NSString *ident, NSString *panelName) {  // a frame's actions menu: an item, or a panel in its submenu
        NSPopUpButton *more = frame ? (NSPopUpButton *)viewWithIdentifier(frame, @"frame.actions") : nil;
        [more.menu.delegate menuNeedsUpdate:more.menu];
        for (NSMenuItem *mi in more.menu.itemArray) {
            if (![mi.identifier isEqualToString:ident]) continue;
            NSMenu *menu = panelName ? mi.submenu : mi.menu;
            const NSInteger at = panelName ? [menu indexOfItemWithTitle:panelName] : [menu indexOfItem:mi];
            if (at >= 0) [menu performActionForItemAtIndex:at];
            break;
        }
        pump(0.4);
    };
    [b.panel orderOut:nil];
    run("Start Logging");
    pump(0.5);
    NSWindow *console = windowIdentified(@"console.window");
    const NSRect was = console.frame;
    [console setFrame:NSMakeRect(NSMinX(was), NSMinY(was), NSWidth(was), 900) display:YES];
    pump(0.2);
    NSMutableArray<NSView *> *frames = [NSMutableArray array];
    collect(console.contentView, NSClassFromString(@"ADIFConsoleFrame"), frames);
    NSView *qsoFrame = nil;  // New QSO's, its whole height (its least 300): there is room for a high frame under it
    for (NSView *f in frames)
        if ([panelView(qsoWindow()) isDescendantOf:f]) qsoFrame = f;
    act(qsoFrame, @"frame.actions.splitdown", @"“Elmer” Operating Aids");
    b.enterCall(@"K1ABC");
    NSView *panel = panelView(b.panel);
    NSSplitView *split = nil;  // the column the panel's frame is in, and where
    NSInteger at = -1;
    for (NSView *v = panel; v && !split; v = v.superview)
        if ([v.superview isKindOfClass:NSSplitView.class] && !((NSSplitView *)v.superview).vertical)
            split = (NSSplitView *)v.superview, at = (NSInteger)[split.subviews indexOfObject:v];
    // Its frame's height is its visible area's: the divider moved for a low frame, a middle one and a high one
    std::string seen, wrong;
    std::set<std::string> forms;
    for (CGFloat height : {130.0, 260.0, 480.0}) {
        const NSInteger last = (NSInteger)split.subviews.count - 1;
        if (at > 0) [split setPosition:at < last ? 0 : NSHeight(split.bounds) - height - split.dividerThickness ofDividerAtIndex:at - 1];
        if (at >= 0 && at < last) [split setPosition:NSMinY(split.subviews[(NSUInteger)at].frame) + height ofDividerAtIndex:at];
        pump(0.3);
        [console.contentView layoutSubtreeIfNeeded];
        const CGFloat area = NSHeight(panel.bounds);
        const std::string got = b.blocks();
        const std::string wanted = area < 120    ? "now send, 2 suggestions wait"
                                   : area <= 320 ? "now send before, 2 suggestions wait"
                                                 : "now send before might";
        forms.insert(wanted);
        seen += (seen.empty() ? "" : "; ") + std::to_string((int)area) + ": " + got;
        if (got != wanted || overlaps(panel)) wrong += " (" + std::to_string((int)area) + ", not " + wanted + ")";
    }
    [console setFrame:was display:YES];
    pump(0.2);
    CHECK(panel.window == console && split && forms.size() == 3 && wrong.empty(),
          "In a console frame: the blocks for the height the frame gives it (%s)%s", seen.c_str(), wrong.c_str());
    for (NSView *v = panel; v; v = v.superview)
        if (viewWithIdentifier(v, @"frame.actions")) {
            act(v, @"frame.actions.close", nil);
            break;
        }
    [console performClose:nil];
    pump(0.3);
}

}  // namespace operatingaidspanel
