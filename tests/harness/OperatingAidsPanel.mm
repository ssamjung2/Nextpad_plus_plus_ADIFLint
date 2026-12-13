// SPDX-License-Identifier: GPL-3.0-or-later

// The Operating Aids panel's checks, on a log of its own, in each operating style: how many suggestions show.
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
    Bench() : doc_(H.doc), path_(H.path) {
        H.doc = "aids panel\n<ADIF_VER:5>3.1.7\n<EOH>\n"
                "<CALL:5>K1ABC <QSO_DATE:8>20261001 <TIME_ON:4>1200 <BAND:3>40m <MODE:3>SSB <NAME:3>Bob <QTH:6>Boston <RST_SENT:2>59 "
                "<RST_RCVD:2>57 <NOTES:31>talked about his 3-element yagi <EOR>\n";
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
    /// A call put in New QSO's CALL at once (as pasted), and waited for until the aids are for it.
    bool enterCall(NSString *call) const {
        NSTextField *field = qsoControl(qso, @"CALL");
        field.stringValue = call;
        [[NSNotificationCenter defaultCenter] postNotificationName:NSControlTextDidChangeNotification object:field];
        const std::string with = std::string("with ") + call.UTF8String;
        return waitUntil([&] { return rows().find(with) != std::string::npos; });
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
    Bench b;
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
}

}  // namespace operatingaidspanel
