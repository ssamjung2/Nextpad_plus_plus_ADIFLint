// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// Appearances' checks: HIG's text styles at the sizes HIG gives, where the harness can see a view's font; and Night Mode over a
// window going full screen and coming out.
//
// Needs:    Sync Activity's capture (its window, and Settings' applications added), for its headline and the Add Application sheet.
// See:      docs/design/WINDOWING_ARCHITECTURE.md, 6 "Theming".

#import "Harness.h"
#import "Parts.h"

namespace appearances {

namespace {

// A font's weight by the name NSFontWeight gives it: regular, medium, semibold, bold or heavy (the nearest).
const char *weightName(NSFont *font) {
    double w = [[font.fontDescriptor objectForKey:NSFontTraitsAttribute][NSFontWeightTrait] doubleValue];
    const std::pair<double, const char *> names[] = {{NSFontWeightRegular, "regular"}, {NSFontWeightMedium, "medium"},
                                                     {NSFontWeightSemibold, "semibold"}, {NSFontWeightBold, "bold"}, {NSFontWeightHeavy, "heavy"}};
    const char *best = "?";
    double off = 1;
    for (const auto &[weight, name] : names)
        if (std::fabs(weight - w) < off) off = std::fabs(weight - w), best = name;
    return best;
}

// "17 bold", "22 bold monospaced": a font as the checks say it.
std::string fontSaid(NSFont *font) {
    if (!font) return "no font";
    char size[16];
    std::snprintf(size, sizeof size, "%g", font.pointSize);
    bool mono = (font.fontDescriptor.symbolicTraits & NSFontDescriptorTraitMonoSpace) != 0;
    return std::string(size) + " " + weightName(font) + (mono ? " monospaced" : "");
}

// The label in `v` whose text is `text`.
NSTextField *labelSaying(NSView *v, NSString *text) {
    NSMutableArray<NSTextField *> *fields = [NSMutableArray array];
    collect(v, NSTextField.class, fields);
    for (NSTextField *f in fields)
        if ([f.stringValue isEqualToString:text]) return f;
    return nil;
}

}  // namespace

#pragma mark - Type

// Each text style where the plugin uses it, at HIG's size (Typography, macOS's built-in styles) and the weight the place asks for:
// Title 1 a page's heading, Title 2 a sheet's title and a task window's headline, Title 3 a group's heading, Callout a row's note,
// Subheadline a pill's text. (QSO Details' call, Title 1 monospaced, is checked in New QSO's lookups, where it shows.)
void type() {
    bool settingsShown = settingsWindow().visible;
    if (!settingsWindow()) run("Settings...");
    NSWindow *sw = settingsWindow();
    NSString *pageWas = settingsPageShown();
    showSettingsPage(@"accounts");
    pump(0.2);
    NSTextField *heading = (NSTextField *)viewWithIdentifier(sw.contentView, @"settings.heading.title");
    CHECK(fontSaid(heading.font) == "22 bold", "Title 1, emphasized: Settings' page heading in 22 points bold (%s)", fontSaid(heading.font).c_str());
    NSTextField *group = labelSaying(madeSettingsPage(@"accounts"), @"Configured Accounts");
    CHECK(fontSaid(group.font) == "15 semibold",
          "Title 3, emphasized: a Settings group's heading in 15 points semibold, \"Configured Accounts\" (%s)", fontSaid(group.font).c_str());
    NSTextField *note = nil;  // the first row on General with a note under its name
    NSMutableArray<NSStackView *> *stacks = [NSMutableArray array];
    collect(madeSettingsPage(@"general"), NSStackView.class, stacks);
    for (NSStackView *s in stacks)
        if (!note && settingRowOf(s) == s && settingRowNote(s).stringValue.length) note = settingRowNote(s);
    CHECK(fontSaid(note.font) == "12 regular", "Callout: a Settings row's note in 12 points (\"%s\": %s)", note.stringValue.UTF8String ?: "none",
          fontSaid(note.font).c_str());

    // A sheet's title: Add Application, opened from Applications and cancelled.
    showSettingsPage(@"applications");
    pump(0.2);
    [(NSButton *)viewWithIdentifier(sw.contentView, @"settings.applications.add") performClick:nil];
    pump(0.2);
    NSWindow *sheet = sw.attachedSheet;
    NSTextField *sheetTitle = sheet ? labelSaying(sheet.contentView, @"Add Application") : nil;
    CHECK(fontSaid(sheetTitle.font) == "17 bold", "Title 2, emphasized: a sheet's title in 17 points bold, Add Application (%s)",
          fontSaid(sheetTitle.font).c_str());
    if (sheet) {
        [findButton(sheet.contentView, @"Cancel") performClick:nil];
        pump(0.2);
        if (sw.attachedSheet) [sw endSheet:sw.attachedSheet];
    }
    if (pageWas) showSettingsPage(pageWas);
    if (!settingsShown) closeSettings();

    // A capability pill's text, made as Settings makes one.
    id pill = ((id (*)(id, SEL, NSString *, NSString *))objc_msgSend)(NSClassFromString(@"ADIFCapabilityPill"),
                                                                    NSSelectorFromString(@"pillWithTitle:symbol:"), @"Upload", @"arrow.up.circle");
    NSFont *pillFont = [pill valueForKey:@"textAttributes"][NSFontAttributeName];
    CHECK(fontSaid(pillFont) == "11 regular", "Subheadline: a capability pill's text in 11 points (%s)", fontSaid(pillFont).c_str());

    // A task window's headline: Sync Activity's.
    run("Sync Activity...");
    NSWindow *mw = windowTitled(@"Sync Activity");
    NSMutableArray<NSTextField *> *fields = [NSMutableArray array];
    collect(mw.contentView, NSTextField.class, fields);
    NSTextField *headline = nil;
    for (NSTextField *f in fields)
        if (f.maximumNumberOfLines == 2) headline = f;
    CHECK(fontSaid(headline.font) == "17 bold", "Title 2, emphasized: Sync Activity's headline in 17 points bold, \"%s\" (%s)",
          headline.stringValue.UTF8String ?: "none", fontSaid(headline.font).c_str());
    [mw orderOut:nil];
}

#pragma mark - Night Mode in full screen

// Night Mode over a window going full screen and coming out (UI/Night.mm): its title bar's views, which AppKit may make anew, red again
// as it goes in and comes out; and AppKit's own window for a full-screen window's title bar and toolbar (NSToolbarFullScreenWindow),
// which holds that window's title bar views, left to them, so nothing goes through the red filter twice.
void night() {
    run("Settings...");
    NSWindow *w = settingsWindow();
    run("Night Mode");
    pump(1.2);  // every window tinted (Night Mode sweeps every second)
    auto chrome = [&]() {  // the views beside the content in the window's frame view: the title bar's container, the background
        NSMutableArray<NSView *> *out = [NSMutableArray array];
        for (NSView *v in w.contentView.superview.subviews)
            if (v != w.contentView) [out addObject:v];
        return out;
    };
    auto red = [&]() {
        bool all = w && w.contentView.contentFilters.count > 0 && chrome().count > 0;
        for (NSView *v in chrome()) all &= v.contentFilters.count > 0;
        return all;
    };
    bool before = red();
    bool again[2] = {false, false};
    int i = 0;
    for (NSNotificationName going : {NSWindowDidEnterFullScreenNotification, NSWindowDidExitFullScreenNotification}) {
        for (NSView *v in chrome()) v.contentFilters = @[];  // as views AppKit made anew for the title bar would be
        [NSNotificationCenter.defaultCenter postNotificationName:going object:w];
        pump(0.1);
        again[i++] = red();
    }
    CHECK(before && again[0] && again[1], "Night Mode: a window's title bar red again as it enters full screen (%d) and leaves it (%d), red "
          "before (%d)", again[0], again[1], before);
    NSWindow *bar = nil;
    if (Class barClass = NSClassFromString(@"NSToolbarFullScreenWindow")) {
        bar = [[barClass alloc] initWithContentRect:NSMakeRect(0, 0, 400, 40) styleMask:NSWindowStyleMaskBorderless
                                            backing:NSBackingStoreBuffered defer:YES];
        bar.releasedWhenClosed = NO;
    }
    pump(1.2);  // a sweep
    bool barLeft = bar && bar.contentView && bar.contentView.contentFilters.count == 0;
    [bar close];
    run("Night Mode");
    pump(0.3);
    doneWithSettings();
    CHECK(barLeft, "Night Mode: AppKit's window for a full-screen window's title bar and toolbar not tinted itself (%s)",
          !bar ? "not made" : bar.contentView.contentFilters.count ? "tinted" : "left");
}

}  // namespace appearances
