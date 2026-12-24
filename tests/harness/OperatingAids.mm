// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// Operating Aids' checks: the aids for New QSO's contact in their own panel, on a log of its own, in Social, Contest, Portable and
// Chasing: your QSOs before and their notes, suggestions (Skip, Note, Dismiss), the scripts filled from New QSO with Copy and Dismiss,
// Station Facts, the menu's options, Prompt Style's layouts (List, Cards, Status Display), text sizes, fonts and colours, VoiceOver.
// The panel is high enough for every block: how much it shows at each height is OperatingAidsPanel.mm's.
//
// Needs:    every part before it of the Interactive Map, Map Display, the Operating view and Clocks: the Map's spots and operating
//           styles, which the aids follow; New QSO as the console leaves it; through them, Activations' station profiles (the
//           scripts' facts).
// Never:    the general pasteboard (Copy goes to the run's own, gClipboard); the network (Portable's spots ask an empty folder of the
//           run's own in place of the fixtures).

#import "Harness.h"
#import "Parts.h"

namespace operatingaids {

using namespace interactivemap;

#pragma mark - Operating Aids

// The aids' log: NOTES among its fields; K1ABC worked before, with notes, and uploaded to QRZ.com; W9XY not uploaded.
void aids() {
    if (!styleBar) return;
    std::string wasDoc = H.doc, wasPath = H.path;
    H.doc = "aids\n<ADIF_VER:5>3.1.7\n<EOH>\n"
            "<CALL:5>K1ABC <QSO_DATE:8>20261001 <TIME_ON:4>1200 <BAND:3>40m <MODE:3>SSB <NAME:3>Bob <QTH:6>Boston <RST_SENT:2>59 "
            "<RST_RCVD:2>57 <NOTES:31>talked about his 3-element yagi <QRZCOM_QSO_UPLOAD_STATUS:1>Y <EOR>\n"
            "<CALL:4>W9XY <QSO_DATE:8>20261002 <TIME_ON:4>1300 <BAND:3>20m <MODE:2>CW <NAME:3>Ann <QTH:7>Madison <RST_SENT:3>599 "
            "<RST_RCVD:3>579 <NOTES:0> <EOR>\n";
    H.path = std::string(tmp.UTF8String) + "/aids.adi";
    notify(NPPN_BUFFERACTIVATED);
    notify(SCN_MODIFIED, 0, 0, SC_MOD_INSERTTEXT);
    pump(0.3);
    run("New QSO...");
    pump(0.3);
    NSWindow *aw = qsoWindow();
    // The aids are in their own panel (Panels menu): opened here, as from the menu.
    auto showAidsPanel = [&]() {
        NSMenuItem *show = nil;
        std::function<void(NSMenu *)> seekPanel = [&](NSMenu *m) {
            for (NSMenuItem *mi in m.itemArray) {
                if ([mi.identifier isEqualToString:@"org.nextpad.adiflint.panels.aids"]) show = mi;
                if (mi.submenu) seekPanel(mi.submenu);
            }
        };
        seekPanel(NSApp.mainMenu);
        if (show) [show.menu performActionForItemAtIndex:[show.menu indexOfItem:show]];
        pump(0.3);
        NSWindow *w = windowIdentified(@"aids.window");
        [w setContentSize:NSMakeSize(360, 640)];
        pump(0.1);
        return w;
    };
    NSWindow *pw = showAidsPanel();
    auto text = [&](NSString *ident) {
        NSControl *c = pw ? (NSControl *)viewWithIdentifier(pw.contentView, ident) : nil;
        return std::string((c ? c.stringValue : @"").UTF8String);
    };
    auto press = [&](NSString *ident) {
        NSButton *b = pw ? (NSButton *)viewWithIdentifier(pw.contentView, ident) : nil;
        [b performClick:nil];
        pump(0.2);
        return b != nil;
    };
    auto rowsSaid = [&]() {
        std::string all;
        for (int k = 0; k < 40; ++k)
            if (NSView *v = viewWithIdentifier(pw.contentView, [NSString stringWithFormat:@"aids.row.%d", k]))
                all += std::string(all.empty() ? "" : " | ") + ((NSTextField *)v).stringValue.UTF8String;
        return all;
    };
    auto typeCall = [&](NSString *call) {  // and the aids are for it: they follow a call once it has settled
        NSTextField *f = qsoControl(aw, @"CALL");
        f.stringValue = call;
        [[NSNotificationCenter defaultCenter] postNotificationName:NSControlTextDidChangeNotification object:f];
        waitUntil([&] { return rowsSaid().find(std::string("with ") + call.UTF8String) != std::string::npos; });
        pump(0.2);
    };
    // The aids' menu (Control-click them): an item by the start of its title, in any submenu.
    auto optionsItem = [&](NSString *prefix) -> std::pair<NSMenu *, NSInteger> {
        NSMenu *m = pw ? viewWithIdentifier(pw.contentView, @"aids").menu : nil;
        std::function<std::pair<NSMenu *, NSInteger>(NSMenu *)> seek = [&](NSMenu *menu) -> std::pair<NSMenu *, NSInteger> {
            for (NSInteger k = 0; k < menu.numberOfItems; ++k) {
                NSMenuItem *mi = [menu itemAtIndex:k];
                if (!mi.submenu && mi.enabled && [mi.title hasPrefix:prefix]) return {menu, k};
                if (mi.submenu)
                    if (auto f = seek(mi.submenu); f.first) return f;
            }
            return {nil, -1};
        };
        return m ? seek(m) : std::pair<NSMenu *, NSInteger>{nil, -1};
    };
    auto firstSuggestion = [&]() -> NSInteger {  // the row of the first suggestion (it has Skip)
        for (int k = 0; k < 40; ++k)
            if (viewWithIdentifier(pw.contentView, [NSString stringWithFormat:@"aids.skip.%d", k])) return k;
        return -1;
    };
    auto scriptRow = [&](NSString *name) -> NSInteger {  // the row of the script of that name, its step opened when it is a closed one
        for (int tries = 0; tries < 2; ++tries)
            for (int k = 0; k < 40; ++k) {
                if (text([NSString stringWithFormat:@"aids.name.%d", k]) == name.UTF8String) return k;
                NSString *step = [NSString stringWithFormat:@"aids.step.%d", k];
                if ([((NSButton *)viewWithIdentifier(pw.contentView, step)).title isEqualToString:name]) {
                    press(step);
                    break;
                }
            }
        return -1;
    };
    auto option = [&](NSString *prefix) {
        auto [menu, k] = optionsItem(prefix);
        if (menu) [menu performActionForItemAtIndex:k];
        pump(0.2);
        return menu != nil;
    };
    CHECK(aw && text(@"aids.title").empty(), "Operating Aids: none with no style chosen");
    styleMenu(@"social");
    typeCall(@"K1ABC");
    snapshot(pw, "aids-social");
    [pw.contentView layoutSubtreeIfNeeded];
    CHECK(overlaps(pw.contentView) == 0, "Operating Aids: each line in a place of its own (%d overlap)", overlaps(pw.contentView));
    std::string social = rowsSaid();
    CHECK(text(@"aids.title") == "Operating Aids" && social.find("Before: 1 QSO with K1ABC, the last 2026-10-01 on 40m SSB") == 0 &&
              social.find("Your notes then: talked about his 3-element yagi") != std::string::npos,
          "Social: your QSO with K1ABC before, and what you noted (%s)", social.c_str());
    NSInteger s0 = firstSuggestion();
    NSString *(^row)(NSInteger) = ^(NSInteger k) { return [NSString stringWithFormat:@"aids.row.%ld", (long)k]; };
    NSString *(^named)(NSString *, NSInteger) = ^(NSString *what, NSInteger k) { return [NSString stringWithFormat:@"aids.%@.%ld", what, (long)k]; };
    std::string first = s0 >= 0 ? text(row(s0)) : "", second = s0 >= 0 ? text(row(s0 + 1)) : "";
    CHECK(s0 > 0 && !first.empty() && !second.empty() && social.find("rig and antenna") == std::string::npos &&
              [((NSTextField *)viewWithIdentifier(pw.contentView, row(s0))).accessibilityLabel hasPrefix:@"Suggestion: "] &&
              !viewWithIdentifier(pw.contentView, @"aids.menu") && viewWithIdentifier(pw.contentView, @"aids").menu &&
              [((NSTextField *)viewWithIdentifier(pw.contentView, @"aids.title")).toolTip hasPrefix:@"Control-click"],
          "Social: two suggestions, none about the antenna the notes have, each said to VoiceOver as a suggestion (%s; %s); "
          "the menu is the aids' Control-click menu, not a button",
          first.c_str(), second.c_str());
    press(named(@"skip", s0));
    CHECK(text(row(s0)) == second, "Skip: the next suggestion moves up (%s)", text(row(s0)).c_str());
    // Note: a few words in NOTES, for you to finish; that topic isn't suggested again.
    NSInteger noteRow = -1;
    for (NSInteger k = s0; k < s0 + 4 && noteRow < 0; ++k)
        if (viewWithIdentifier(pw.contentView, named(@"note", k))) noteRow = k;
    std::string noted = noteRow >= 0 ? text(row(noteRow)) : "";
    press(named(@"note", noteRow));
    std::string notes = qsoControl(aw, @"NOTES").stringValue.UTF8String;
    CHECK(noteRow >= 0 && notes.size() > 2 && notes.back() == ' ' && notes.find(':') != std::string::npos &&
              rowsSaid().find(noted) == std::string::npos && [aw.firstResponder isKindOfClass:NSTextView.class],
          "Note: \"%s\" in NOTES to finish, the caret there; %s not suggested again", notes.c_str(), noted.c_str());
    s0 = firstSuggestion();
    std::string dismissedText = text(row(s0));
    press(named(@"dismiss", s0));
    CHECK(!iniValue("aidsDismissed").empty() && rowsSaid().find(dismissedText) == std::string::npos,
          "Dismiss: %s gone, and kept gone (%s)", dismissedText.c_str(), iniValue("aidsDismissed").c_str());
    option(@"1");
    s0 = firstSuggestion();
    bool minimal = s0 >= 0 && !viewWithIdentifier(pw.contentView, named(@"skip", s0 + 1));
    option(@"Off");  // the suggestions alone stop
    bool off = text(@"aids.title") == "Operating Aids" && firstSuggestion() < 0 && rowsSaid().find("Before: 1 QSO with K1ABC") == 0;
    option(@"2");
    option(@"Station and antenna");  // a topic off
    bool topicOff = iniValue("aidsTopicsOffSocial").find("station") != std::string::npos;
    option(@"Station and antenna");
    CHECK(minimal && off && topicOff && iniValue("aidsLevelSocial") == "standard",
          "Options: one suggestion, none (the rest as it was), two again; a topic turned off and on (%s)", iniValue("aidsTopicsOffSocial").c_str());
    CHECK(optionsItem(@"Work and projects").first &&
              [optionsItem(@"Work and projects").first itemAtIndex:optionsItem(@"Work and projects").second].state == NSControlStateValueOff &&
              optionsItem(@"Good practice").first,
          "Options: work and projects (and stage of life) off until turned on; good practice a topic");
    option(@"Bring Back Dismissed");
    CHECK(iniValue("aidsDismissed").empty(), "Options: the dismissed suggestions brought back");
    {  // The aids are in their panel only: closed and opened again, as they were (kept while it is closed); none in New QSO
        std::string before = rowsSaid();
        [pw performClose:nil];
        pump(0.3);
        bool closed = !pw.visible;
        pw = showAidsPanel();
        CHECK(closed && pw.visible && rowsSaid() == before && text(@"aids.title") == "Operating Aids" &&
                  !viewWithIdentifier(aw.contentView, @"newqso.aids") && !viewWithIdentifier(aw.contentView, @"aids"),
              "Operating Aids in their own panel: closed and opened again as they were (%s); none in New QSO", rowsSaid().c_str());
    }
    NSString *hideTip = viewWithIdentifier(pw.contentView, @"aids.hide").toolTip;
    CHECK([hideTip isEqualToString:@"Hide Operating Aids until ADIF Lint starts again"],
          "Hide's tip says what it does, and sends no one to Suggestions at Once, which hides only the suggestions: %s", hideTip.UTF8String);
    press(@"aids.hide");
    bool hid = text(@"aids.title") == "Operating Aids: hidden" && rowsSaid().empty() && viewWithIdentifier(pw.contentView, @"aids.show") &&
               viewWithIdentifier(pw.contentView, @"aids").menu;
    press(@"aids.show");
    CHECK(hid && text(@"aids.title") == "Operating Aids" && !rowsSaid().empty(), "Hide for the session, then Show (the menu there all along)");
    {  // Before: the earlier QSOs listed, with their name, QTH and reports; as many as the menu says
        std::string said = rowsSaid();
        bool listed = said.find("2026-10-01 12:00  ·  40m SSB  ·  Bob, Boston  ·  59/57") != std::string::npos;
        option(@"None");
        bool none = rowsSaid().find("Before:") == std::string::npos && iniValue("aidsHistorySocial") == "0";
        option(@"The Last Three");
        CHECK(listed && none && rowsSaid().find("Before:") != std::string::npos && iniValue("aidsHistorySocial") == "3",
              "Previous QSOs: K1ABC's, with name, QTH and reports; none; three again (%s)", said.c_str());
    }
    {  // Scripts: for the mode (CW, chosen in the menu), written out with New QSO's fields, the station's and its Station Facts
        NSPopUpButton *stationPopup = (NSPopUpButton *)viewWithIdentifier(aw.contentView, @"qso.station");
        [stationPopup selectItemWithTitle:@"Portable"];
        [stationPopup sendAction:stationPopup.action to:stationPopup.target];
        pump(0.3);
        option(@"CW");
        NSInteger report = scriptRow(@"Report, name and QTH");
        std::string said = report >= 0 ? text(row(report)) : "";
        CHECK(iniValue("aidsScriptsMode") == "cw" && text(@"aids.heading.send") == "Send next · CW" &&
                  said.find("K1ABC DE KW9D R TNX FER CALL RST ") == 0 && said.find("NAME {MYNAME} {MYNAME}") != std::string::npos &&
                  [viewWithIdentifier(pw.contentView, row(report)).toolTip containsString:@"{MYNAME}"],
              "Scripts: CW's, K1ABC and KW9D written out; {MYNAME} not known yet, and said so (%s)", said.c_str());
        // Station Facts, from the menu: Settings' Station & Profiles, at New QSO's profile's facts.
        option(@"Station Facts");
        pump(0.2);
        NSWindow *setWin = settingsWindow();
        NSView *pcard = setWin ? viewWithIdentifier(setWin.contentView, @"settings.profile.Portable") : nil;
        auto factBox = [&](NSString *ident) { return pcard ? (NSTextField *)viewWithIdentifier(pcard, ident) : nil; };
        auto fact = [&](NSString *ident, NSString *value) { factBox(ident).stringValue = value; };
        auto saveFacts = [&]() {
            [findButton(pcard, @"Save") performClick:nil];
            pump(0.3);
        };
        NSView *profilesPage = setWin ? viewWithIdentifier(setWin.contentView, @"settings.page.station") : nil;
        bool forPortable = setWin.visible && profilesPage && !profilesPage.hidden && pcard &&
                           !viewWithIdentifier(pcard, @"profile.body").hidden &&
                           [factBox(@"profile.field.MY_RIG").stringValue isEqualToString:@"Elecraft T1"] &&
                           [setWin.firstResponder isKindOfClass:NSTextView.class] &&
                           ((NSTextView *)setWin.firstResponder).delegate == (id)factBox(@"profile.fact.NAME");
        fact(@"profile.fact.NAME", @"Andy");
        fact(@"profile.fact.QTH", @"Indianapolis");
        fact(@"profile.fact.WEATHER", @"sunny");
        fact(@"profile.field.TX_PWR", @"lots");
        saveFacts();
        bool refused = [factBox(@"profile.status").stringValue hasPrefix:@"Power is a number"];
        fact(@"profile.field.TX_PWR", @"5");
        saveFacts();
        NSString *profilesFile = [NSString stringWithContentsOfFile:[tmp stringByAppendingPathComponent:@"ADIFLint-profiles.adi"]
                                                           encoding:NSUTF8StringEncoding
                                                              error:nil];
        report = scriptRow(@"Report, name and QTH");
        said = report >= 0 ? text(row(report)) : "";
        NSInteger weather = scriptRow(@"Your weather");
        const std::string weatherSaid = weather >= 0 ? text(row(weather)) : "";
        report = scriptRow(@"Report, name and QTH");
        CHECK(forPortable && refused && [profilesFile containsString:@"<APP_ADIFLINT_FACT_NAME:4>Andy"] &&
                  [profilesFile containsString:@"<APP_ADIFLINT_FACT_WEATHER:5>sunny"] && ![profilesFile containsString:@"<MY_NAME"] &&
                  said.find("NAME Andy Andy QTH Indianapolis Indianapolis HW CPY? K1ABC DE KW9D KN") != std::string::npos &&
                  weatherSaid == "WEATHER sunny",
              "Station Facts: in Settings at the profile's facts; a power that isn't a number refused; kept with the profile, never as "
              "a QSO's field; the scripts say them (%s)",
              said.c_str());
        closeSettings();
        {  // Copy as VoiceOver says it: named for the script it copies, as its row is said ("Report, name and QTH: K1ABC DE ...")
            NSButton *copyButton = (NSButton *)viewWithIdentifier(pw.contentView, named(@"copy", report));
            NSString *spoken = copyButton.accessibilityLabel ?: @"";
            CHECK([spoken isEqualToString:@"Copy: Report, name and QTH"] &&
                      [copyButton.toolTip isEqualToString:@"Copy the script, as written out, to paste into your keyer or digital-mode program"],
                  "Copy: VoiceOver says which script it copies (%s), its tooltip what it is for", spoken.UTF8String);
        }
        // Copy: the script as written out, on the clipboard (the run's own, empty before the press).
        [gClipboard clearContents];
        bool copyLink = press(named(@"copy", report));
        NSString *copied = [gClipboard stringForType:NSPasteboardTypeString];
        CHECK(copyLink && copied && said == copied.UTF8String, "Copy: the script as written out (%s; its Copy link %s)", copied.UTF8String,
              copyLink ? "pressed" : "not found");
        // A script hidden from the menu, and shown again: kept in the scripts file.
        option(@"Report, name and QTH");
        NSString *scriptsFile = [NSString stringWithContentsOfFile:[tmp stringByAppendingPathComponent:@"ADIFLint-scripts.adi"]
                                                          encoding:NSUTF8StringEncoding
                                                             error:nil];
        bool hidden = scriptRow(@"Report, name and QTH") < 0 && [scriptsFile containsString:@"<APP_ADIFLINT_SCRIPT:16>social.cw.report"] &&
                      [scriptsFile containsString:@"<APP_ADIFLINT_SCRIPT_SHOWN:1>N"];
        option(@"Report, name and QTH");
        CHECK(hidden && scriptRow(@"Report, name and QTH") >= 0, "Scripts: hidden from the menu, and shown again (kept in ADIFLint-scripts.adi)");
    }
    // The appearance matrix's (ADIFLINT_SNAPSHOT_DIR only): the aids in each text size and layout, in each look, here where they have lines.
    looks::aids(pw, viewWithIdentifier(pw.contentView, @"aids"), [&](NSString *item) { option(item); });
    {  // How the aids look: text size, layout, font, colour; kept
        NSView *av = viewWithIdentifier(pw.contentView, @"aids");
        auto titleFont = [&]() { return ((NSTextField *)viewWithIdentifier(pw.contentView, @"aids.title")).font; };
        std::function<bool(NSView *, NSString *)> has = [&](NSView *v, NSString *cls) {
            for (NSView *k in v.subviews)
                if ([NSStringFromClass(k.class) isEqualToString:cls] || has(k, cls)) return true;
            return false;
        };
        option(@"Large");
        bool large = titleFont().pointSize == 17 && iniValue("aidsTextSize") == "large";
        option(@"Cards");
        bool cards = has(av, @"ADIFAidCard");
        [pw.contentView layoutSubtreeIfNeeded];
        cards = cards && overlaps(pw.contentView) == 0;
        option(@"Monospaced");
        bool mono = titleFont().isFixedPitch;
        option(@"The Operating Style's");
        [pw setContentSize:NSMakeSize(440, 520)];
        [pw.contentView layoutSubtreeIfNeeded];
        snapshot(pw, "aids-scripts");
        option(@"Medium");
        option(@"Status Display");
        [pw.contentView layoutSubtreeIfNeeded];
        // The Status Display: the block drawn round the lines (its inset), no cards.
        bool display = ((NSStackView *)av).edgeInsets.top == 8 && !has(av, @"ADIFAidCard") && overlaps(pw.contentView) == 0;
        option(@"Green");
        snapshot(pw, "aids-display");
        CHECK(large && cards && mono && display && iniValue("aidsLayout") == "display" && iniValue("aidsFont") == "monospaced" &&
                  iniValue("aidsColour") == "green",
              "Prompt Style: large text, cards, monospaced, the style's colour, a status display in green; kept");
        option(@"Small");
        option(@"List");
        option(@"System");
        option(@"Plain");
        CHECK(((NSStackView *)av).edgeInsets.top == 0 && !has(av, @"ADIFAidCard") && titleFont().pointSize == NSFont.smallSystemFontSize,
              "Prompt Style: back to a plain list");
        {  // Each text size on HIG's text styles: the title and a script's words in its style, the script's name in the style under it,
           // semibold (each in the system font: Small, List and System are chosen)
            const struct {
                NSString *size;
                CGFloat text, name;
            } sizes[] = {{@"Small", 11, 10}, {@"Medium", 13, 12}, {@"Large", 17, 15}};
            NSInteger script = scriptRow(@"Report, name and QTH");
            std::string got;
            bool styled = script >= 0;
            for (const auto &size : sizes) {
                option(size.size);
                auto field = [&](NSString *what) {
                    return (NSTextField *)viewWithIdentifier(pw.contentView, [NSString stringWithFormat:@"aids.%@.%ld", what, (long)script]);
                };
                NSAttributedString *words = field(@"row").attributedStringValue;
                NSFont *line = words.length ? [words attribute:NSFontAttributeName atIndex:0 effectiveRange:nil] : nil, *name = field(@"name").font;
                bool semibold = std::fabs([[name.fontDescriptor objectForKey:NSFontTraitsAttribute][NSFontWeightTrait] doubleValue] -
                                          NSFontWeightSemibold) < 0.01;
                styled = styled && titleFont().pointSize == size.text && line.pointSize == size.text && name.pointSize == size.name && semibold;
                char said[96];
                std::snprintf(said, sizeof said, "%s%s: title %g, words %g, name %g%s", got.empty() ? "" : "; ", size.size.UTF8String,
                              titleFont().pointSize, line.pointSize, name.pointSize, semibold ? " semibold" : "");
                got += said;
            }
            option(@"Small");
            CHECK(styled, "Text sizes on HIG's text styles: Small 11 points, a script's name 10 semibold (Subheadline, Footnote); Medium 13 "
                          "and 12 (Body, Callout); Large 17 and 15 (Title 2, Title 3) (%s)",
                  got.c_str());
        }
        // The layouts line by line: what each draws, where each script's links sit, the Status Display's colours.
        auto inside = [&](NSView *v, NSString *cls) -> NSView * {  // v's nearest enclosing view of that class, up to the aids
            for (NSView *p = v.superview; p && p != av; p = p.superview)
                if ([NSStringFromClass(p.class) isEqualToString:cls]) return p;
            return nil;
        };
        std::function<int(NSView *, NSString *)> count = [&](NSView *v, NSString *cls) {
            int n = 0;
            for (NSView *k in v.subviews) n += [NSStringFromClass(k.class) isEqualToString:cls] + count(k, cls);
            return n;
        };
        {  // Cards: a card for each block, every line of it inside, its heading too; no message bubbles
            option(@"Cards");
            [pw.contentView layoutSubtreeIfNeeded];
            int lines = 0, carded = 0;
            std::set<NSView *> cardsHolding;
            for (int k = 0; k < 40; ++k)
                if (NSView *v = viewWithIdentifier(pw.contentView, row(k)) ?: viewWithIdentifier(pw.contentView, named(@"step", k))) {
                    ++lines;
                    if (NSView *card = inside(v, @"ADIFAidCard")) ++carded, cardsHolding.insert(card);
                }
            std::string blocks;
            bool own = true;  // each block's view is its card, its heading (but Before's, whose first line says it) inside
            for (NSString *block in @[ @"before", @"send", @"might" ]) {
                NSView *card = viewWithIdentifier(pw.contentView, [@"aids.block." stringByAppendingString:block]);
                NSView *heading = viewWithIdentifier(pw.contentView, [@"aids.heading." stringByAppendingString:block]);
                own = own && cardsHolding.count(card) && (heading ? inside(heading, @"ADIFAidCard") == card : [block isEqualToString:@"before"]);
                blocks += std::string(blocks.empty() ? "" : ", ") +
                          (heading ? ((NSTextField *)heading).stringValue : card.accessibilityLabel).UTF8String;
            }
            int cards = count(av, @"ADIFAidCard"), bubbles = count(av, @"ADIFAidBubble");
            CHECK(lines > 4 && carded == lines && cards == 3 && (int)cardsHolding.size() == 3 && own && bubbles == 0,
                  "Cards: each block on a card of its own, its lines and its heading inside (%s: %d lines, %d on cards, %d cards); no message "
                  "bubbles (%d)",
                  blocks.c_str(), lines, carded, cards, bubbles);
        }
        {  // In each layout and text size, each step opened: its script's Copy and Dismiss inside its box, at its trailing end after its
           // name, Copy first, on its name's line; the box and the closed steps inside their block; nothing overlapping
            std::string misplaced;
            int laid = 0, scripts = 0, overlapping = 0;
            auto steps = [&]() {  // the names of the steps, open and closed, in order
                NSMutableArray<NSString *> *names = [NSMutableArray array];
                for (int k = 0; k < 40; ++k) {
                    NSTextField *name = (NSTextField *)viewWithIdentifier(pw.contentView, named(@"name", k));
                    NSButton *closed = (NSButton *)viewWithIdentifier(pw.contentView, named(@"step", k));
                    if (name || closed) [names addObject:name ? name.stringValue : closed.title];
                }
                return names;
            };
            for (NSString *layout in @[ @"List", @"Cards", @"Status Display" ])
                for (NSString *size in @[ @"Small", @"Medium", @"Large" ]) {
                    option(layout);
                    option(size);
                    ++laid;
                    for (NSString *step in steps()) {
                        NSInteger k = scriptRow(step);
                        [pw.contentView layoutSubtreeIfNeeded];
                        overlapping += overlaps(pw.contentView);
                        ++scripts;
                        auto control = [&](NSString *what) { return viewWithIdentifier(pw.contentView, named(what, k)); };
                        NSView *name = control(@"name"), *copy = control(@"copy"), *dismiss = control(@"dismiss");
                        NSView *box = copy ? inside(copy, @"ADIFAidScriptBox") : nil;
                        auto inWindow = [](NSView *v) { return [v convertRect:v.bounds toView:nil]; };
                        const NSRect r = inWindow(box), c = inWindow(copy), d = inWindow(dismiss), n = inWindow(name);
                        const NSRect block = NSInsetRect(inWindow(viewWithIdentifier(pw.contentView, @"aids.block.send")), -0.5, -0.5);
                        bool in = box && dismiss && NSContainsRect(r, c) && NSContainsRect(r, d) && NSContainsRect(block, r);
                        for (int other = 0; other < 40; ++other)
                            if (NSView *closed = viewWithIdentifier(pw.contentView, named(@"step", other)))
                                in = in && NSContainsRect(block, inWindow(closed));
                        bool trailing = NSMaxX(r) - NSMaxX(d) <= 10 && NSMaxX(c) <= NSMinX(d) && NSMinX(c) >= NSMaxX(n) - 0.5;
                        bool onName = std::fabs(NSMidY(c) - NSMidY(n)) <= NSHeight(c) / 2 && std::fabs(NSMidY(d) - NSMidY(n)) <= NSHeight(d) / 2;
                        if (!(in && trailing && onName))
                            misplaced += std::string("; ") + layout.UTF8String + " " + size.UTF8String + " " + step.UTF8String + ": box " +
                                         NSStringFromRect(r).UTF8String + ", Copy " + NSStringFromRect(c).UTF8String + ", Dismiss " +
                                         NSStringFromRect(d).UTF8String;
                    }
                }
            option(@"Small");
            option(@"List");
            CHECK(laid == 9 && scripts >= 9 * 4 && misplaced.empty() && overlapping == 0,
                  "Each layout at each text size, each step opened: its script's Copy and Dismiss inside its box, at its trailing end, on its "
                  "name's line, the box and the closed steps in their block; nothing overlaps (%d layouts and sizes, %d scripts, %d overlaps%s)",
                  laid, scripts, overlapping, misplaced.c_str());
        }
        {  // The Status Display in the Clocks' palette: in green, its block a green clock's (UTC's), the same in light and dark;
           // in Night Mode tinted as the clocks are, by its window's red filter, its own colours as they were
            option(@"Status Display");
            option(@"Green");
            [pw.contentView layoutSubtreeIfNeeded];
            auto drawn = [&](NSPoint at) -> int {  // the aids' colour at a point of theirs, as drawn (0xRRGGBB, sRGB)
                NSColor *c = drawnColour(drawnImage(av), av, at);
                return c ? (int)std::lround(c.redComponent * 255) << 16 | (int)std::lround(c.greenComponent * 255) << 8 |
                               (int)std::lround(c.blueComponent * 255)
                         : -1;
            };
            auto hexOf = [](CGColorRef cg) -> int {
                NSColor *c = cg ? [[NSColor colorWithCGColor:cg] colorUsingColorSpace:NSColorSpace.sRGBColorSpace] : nil;
                return c ? (int)std::lround(c.redComponent * 255) << 16 | (int)std::lround(c.greenComponent * 255) << 8 |
                               (int)std::lround(c.blueComponent * 255)
                         : -2;
            };
            auto same = [](int a, int b) {  // within a step of each channel (rounding)
                for (int shift : {16, 8, 0})
                    if (a < 0 || b < 0 || std::abs(((a >> shift) & 255) - ((b >> shift) & 255)) > 1) return false;
                return true;
            };
            const NSPoint fillAt = NSMakePoint(4.5, NSHeight(av.bounds) / 2), edgeAt = NSMakePoint(0.5, NSHeight(av.bounds) / 2);
            NSAppearance *was = pw.appearance;
            pw.appearance = [NSAppearance appearanceNamed:NSAppearanceNameAqua];
            int lightFill = drawn(fillAt), lightEdge = drawn(edgeAt);
            pw.appearance = [NSAppearance appearanceNamed:NSAppearanceNameDarkAqua];
            int darkFill = drawn(fillAt), darkEdge = drawn(edgeAt);
            pw.appearance = was;
            NSWindow *cw = showPanel(@"clocks", @"Clocks");
            NSView *utc = cw ? viewWithIdentifier(cw.contentView, @"clock.utc") : nil;
            int clockBack = hexOf(utc.layer.backgroundColor), clockBorder = hexOf(utc.layer.borderColor);
            CHECK(utc && same(lightFill, clockBack) && same(lightEdge, clockBorder) && same(darkFill, lightFill) && same(darkEdge, lightEdge),
                  "Status Display in green: its block a green clock's, the same light and dark (block %06X, border %06X; dark %06X, %06X; "
                  "UTC's clock %06X, %06X)",
                  lightFill, lightEdge, darkFill, darkEdge, clockBack, clockBorder);
            auto filterAbove = [&](NSView *v, int *n) -> CIFilter * {  // the content filters from v up: how many views have one, the first
                CIFilter *first = nil;
                *n = 0;
                for (NSView *p = v; p; p = p.superview)
                    if (p.contentFilters.count) ++*n, first = first ?: p.contentFilters.firstObject;
                return first;
            };
            run("Night Mode");
            pump(0.2);
            int aidsFilters = 0, clockFilters = 0;
            CIFilter *aidsTint = filterAbove(av, &aidsFilters), *clockTint = filterAbove(utc, &clockFilters);
            bool alike = aidsTint && clockTint && [aidsTint.name isEqualToString:clockTint.name] &&
                         [[aidsTint valueForKey:@"inputRVector"] isEqual:[clockTint valueForKey:@"inputRVector"]] &&
                         [[aidsTint valueForKey:@"inputGVector"] isEqual:[clockTint valueForKey:@"inputGVector"]];
            int nightFill = drawn(fillAt), nightEdge = drawn(edgeAt);
            run("Night Mode");
            pump(0.2);
            [cw performClose:nil];
            pump(0.2);
            CHECK(aidsFilters == 1 && clockFilters == 1 && alike && same(nightFill, clockBack) && same(nightEdge, clockBorder),
                  "Status Display in Night Mode: tinted as the clocks are, once, by the same red filter (%d, %d, %s), its block in its own "
                  "colours under it (%06X, %06X)",
                  aidsFilters, clockFilters, aidsTint.name.UTF8String ?: "none", nightFill, nightEdge);
            option(@"Plain");
            option(@"List");
        }
        option(@"From New QSO's Mode");
    }
    {  // Contest: the contest and its exchange (or that none is running), and contest practice
        styleMenu(@"contest");
        std::string contestSaid = rowsSaid();
        NSInteger c0 = firstSuggestion();
        CHECK(text(@"aids.title") == "Operating Aids" &&
                  (contestSaid.find("No contest is running") != std::string::npos || contestSaid.find("Still to copy") != std::string::npos) &&
                  c0 >= 0 && !text(row(c0)).empty(),
              "Contest: the contest, or that none is running, then practice (%s)", contestSaid.c_str());
    }
    // Portable: the station's state as facts, then a brief suggestion. The log as saved: the plugin's writes before left it modified.
    H.modified = false;
    styleMenu(@"portable");
    typeCall(@"N0NEW");
    snapshot(pw, "aids-portable");
    std::string portable = rowsSaid();
    CHECK(text(@"aids.title") == "Operating Aids" && portable.find("Ready to log") != std::string::npos &&
              portable.find("Duplicate check: not in this log") != std::string::npos && portable.find("Saved locally") != std::string::npos &&
              portable.find("Waiting to sync: 1 QSO not yet uploaded to QRZ.com") != std::string::npos,
          "Portable: ready, the duplicate check, saved, waiting to sync (%s)", portable.c_str());
    {  // Portable's lighter network: the spots on, Spothole every 5 minutes, no DX cluster or live feed kept open
        // (its requests logged in a folder of the test's own, not the repository's fixtures)
        std::string wasFake = getenv("ADIFLINT_FAKE_LOOKUP_DIR") ?: "";
        NSString *quiet = [tmp stringByAppendingPathComponent:@"portable-net"];
        [[NSFileManager defaultManager] createDirectoryAtPath:quiet withIntermediateDirectories:YES attributes:nil error:nil];
        setenv("ADIFLINT_FAKE_LOOKUP_DIR", quiet.UTF8String, 1);
        NSButton *spotsBox = (NSButton *)viewWithIdentifier(mapw.contentView, @"map.show.spots");
        setBox(spotsBox, true);
        pump(0.3);
        [(NSButton *)viewWithIdentifier(mapw.contentView, @"map.spots.open") performClick:nil];
        pump(0.2);
        NSTextField *feeds = nil;
        for (NSWindow *w in NSApp.windows)
            if (!feeds) feeds = (NSTextField *)viewWithIdentifier(w.contentView, @"map.spots.status");
        typeCall(@"N0NEW");
        std::string said = rowsSaid();
        CHECK([feeds.stringValue containsString:@"DX cluster: off in the Portable style"] &&
                  said.find("Spots every 5 minutes; the DX cluster and live feeds stay off") != std::string::npos,
              "Portable: the DX cluster off and the spots every 5 minutes, as the feeds and the aids say (%s)",
              [feeds.stringValue stringByReplacingOccurrencesOfString:@"\n" withString:@" | "].UTF8String);
        for (NSWindow *w in [NSApp.windows copy])
            if (viewWithIdentifier(w.contentView, @"map.spots")) [w orderOut:nil];
        setBox(spotsBox, false);
        setenv("ADIFLINT_FAKE_LOOKUP_DIR", wasFake.c_str(), 1);
    }
    H.modified = true;
    run("Offline Mode");
    typeCall(@"K1ABC");
    portable = rowsSaid();
    CHECK(portable.find("Not saved yet") != std::string::npos && portable.find("Offline: 1 QSO waits to upload") != std::string::npos &&
              portable.find("Offline Mode: nothing is fetched or sent") != std::string::npos,
          "Portable: not saved yet, offline and waiting (%s)", portable.c_str());
    run("Offline Mode");
    H.modified = false;
    styleMenu(@"chasing");
    {  // Chasing: the spots ranked as opportunities, each explained; Next in the aids, the Map's button and keys; on after a QSO
        wfBar.selectedSegment = 1;  // On the Air, all spots: several opportunities to step through
        [wfBar sendAction:wfBar.action to:wfBar.target];
        pump(0.3);
        NSButton *liveSpots = (NSButton *)viewWithIdentifier(mapw.contentView, @"map.show.spots");
        bool spotsWere = liveSpots.state == NSControlStateValueOn;
        if (!spotsWere) {
            liveSpots.state = NSControlStateValueOn;
            [liveSpots sendAction:liveSpots.action to:liveSpots.target];
            pump(0.6);
        }
        // Every spot (Clear) of the last 30 minutes: Chasing keeps the plain DX spots outside your entity that are needed on their
        // band, here 1A0KM alone, and Start Logging left the last 5 minutes.
        [(NSButton *)viewWithIdentifier(mapw.contentView, @"map.filter.clear") performClick:nil];
        if (NSPopUpButton *age = (NSPopUpButton *)viewWithIdentifier(mapw.contentView, @"map.filter.age")) {
            [age selectItemWithTitle:@"Last 30 minutes"];
            [age sendAction:age.action to:age.target];
        }
        pump(0.5);
        auto chosenCall = [&]() -> std::string {  // the spot chosen on the map, as the selected panel names it
            NSTextField *t = (NSTextField *)viewWithIdentifier(mapw.contentView, @"map.contact.title");
            return t ? std::string(t.stringValue.UTF8String) : std::string();
        };
        auto nextLine = [&]() -> std::pair<NSInteger, std::string> {
            for (int k = 0; k < 6; ++k)
                if (viewWithIdentifier(pw.contentView, [NSString stringWithFormat:@"aids.next.%d", k]))
                    return {k, text([NSString stringWithFormat:@"aids.row.%d", k])};
            return {-1, ""};
        };
        auto callIn = [](const std::string &line) {  // "Next: K1ABC on 14025 kHz CW. ..."
            size_t on = line.find(" on ");
            return line.size() > 6 && on != std::string::npos ? line.substr(6, on - 6) : std::string();
        };
        auto [row, line] = nextLine();
        std::string named = callIn(line);
        CHECK(text(@"aids.title") == "Operating Aids" && row >= 0 && line.find("Next: ") == 0 &&
                  line.find("Spotted ") != std::string::npos && !named.empty(),
              "Chasing's aids: the next opportunity, why it matters and how fresh, with Next (%s)", rowsSaid().c_str());
        press([NSString stringWithFormat:@"aids.next.%ld", (long)row]);
        pump(0.3);
        std::string first = chosenCall();
        auto [row2, line2] = nextLine();
        NSButton *nextButton = (NSButton *)viewWithIdentifier(mapw.contentView, @"map.next");
        CHECK(!named.empty() && first.find(named) == 0 && nextButton && !nextButton.hidden && callIn(line2) != named,
              "Next chooses on the map the opportunity the aids named (%s: %s), and they name the one after it (%s)", named.c_str(), first.c_str(),
              line2.c_str());
        [nextButton performClick:nil];
        pump(0.3);
        std::string second = chosenCall();
        NSEvent *back = [NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint
                                    modifierFlags:NSEventModifierFlagCommand | NSEventModifierFlagOption | NSEventModifierFlagShift timestamp:0
                                     windowNumber:mapw.windowNumber
                                          context:nil characters:@"G" charactersIgnoringModifiers:@"g" isARepeat:NO keyCode:5];
        bool took = [mapw performKeyEquivalent:back];
        pump(0.3);
        CHECK(!second.empty() && second != first && took && chosenCall() == first,
              "Next Opportunity: the one after it (%s); Option-Shift-Command-G the one before again (%s)", second.c_str(), chosenCall().c_str());
        // Use it in New QSO and log it: on to the next opportunity.
        if (NSButton *use = (NSButton *)viewWithIdentifier(mapw.contentView, @"map.spots.use")) [use performClick:nil];
        pump(0.3);
        std::string usedCall = qsoControl(aw, @"CALL").stringValue.UTF8String;
        {  // The form 5 kHz from the spot: the warning leads, larger than the rest; back on it, no warning
            NSTextField *freq = qsoControl(aw, @"FREQ");
            NSString *onIt = [freq.stringValue copy];
            auto tune = [&](NSString *to, bool warned) {
                freq.stringValue = to;
                [[NSNotificationCenter defaultCenter] postNotificationName:NSControlTextDidChangeNotification object:freq];
                waitUntil([&] { return (rowsSaid().find("The spot says ") != std::string::npos) == warned; }, 3);
                return text(@"aids.row.0");
            };
            auto size = [&]() {  // the first line's
                NSAttributedString *words = ((NSTextField *)viewWithIdentifier(pw.contentView, @"aids.row.0")).attributedStringValue;
                return words.length ? ((NSFont *)[words attribute:NSFontAttributeName atIndex:0 effectiveRange:nil]).pointSize : 0;
            };
            const std::string warning = tune([NSString stringWithFormat:@"%.4f", onIt.doubleValue + 0.005], true);
            const CGFloat large = size();
            const std::string after = tune(onIt, false);
            CHECK(onIt.doubleValue > 0 && warning.find("The spot says ") == 0 && large > NSFont.smallSystemFontSize &&
                      after.find("The spot says ") != 0,
                  "Chasing: the form 5 kHz from the spot, the warning first and larger (%s, %g points); back on it: %s", warning.c_str(), large,
                  after.c_str());
        }
        H.modified = true;
        [findButton(aw.contentView, @"Log QSO") performClick:nil];
        pump(1.0);
        H.modified = false;
        CHECK(!usedCall.empty() && first.find(usedCall) == 0 && !chosenCall().empty() && chosenCall().find(usedCall) != 0,
              "Logged %s from the spot: on to the next opportunity (%s)", usedCall.c_str(), chosenCall().c_str());
        if (!spotsWere) {
            liveSpots.state = NSControlStateValueOff;
            [liveSpots sendAction:liveSpots.action to:liveSpots.target];
        }
    }
    {  // Closed, the aids aren't worked out: a call settled meanwhile leaves the hidden panel as it was. Opened, they are the call's.
        styleMenu(@"social");
        typeCall(@"K1ABC");
        const std::string open = rowsSaid();
        [pw performClose:nil];
        pump(0.3);
        NSTextField *call = qsoControl(aw, @"CALL");
        call.stringValue = @"W9ZZZ";
        [[NSNotificationCenter defaultCenter] postNotificationName:NSControlTextDidChangeNotification object:call];
        [[NSNotificationCenter defaultCenter] postNotificationName:NSControlTextDidEndEditingNotification object:call];
        pump(1.2);
        const std::string hidden = rowsSaid();
        pw = showAidsPanel();
        pump(0.3);
        const std::string shown = rowsSaid();
        CHECK(open.find("with K1ABC") != std::string::npos && hidden == open && !shown.empty() && shown.find("K1ABC") == std::string::npos,
              "Operating Aids closed: W9ZZZ settled leaves them as they were (%s); opened, they are W9ZZZ's (%s)", hidden.c_str(), shown.c_str());
        call.stringValue = @"";
        [[NSNotificationCenter defaultCenter] postNotificationName:NSControlTextDidChangeNotification object:call];
        pump(0.3);
    }
    styleMenu(@"No Style");
    [aw orderOut:nil];
    H.doc = wasDoc, H.path = wasPath;
    notify(NPPN_BUFFERACTIVATED);
    notify(SCN_MODIFIED, 0, 0, SC_MOD_INSERTTEXT);
    pump(0.3);
}

}  // namespace operatingaids
