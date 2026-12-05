// SPDX-License-Identifier: GPL-3.0-or-later

// The appearance matrix (docs/WINDOWING_ARCHITECTURE.md, G16): with ADIFLINT_SNAPSHOT_DIR set, each panel but the Map, each Settings
// page, the tool windows and the sheets pictured in light, in dark and under Night Mode, as looks/<name>-<look>.png there, and what
// each was drawn in (its appearance's name) in looks/facts.txt. Without it, nothing: no check, nothing shown. Pictures taken before
// and after a change of the look compare one by one.
//
// Increase Contrast is the Mac's own setting (System Settings, Accessibility, Display), never changed here: while it is on, AppKit
// gives views the accessibility appearances, which can't be set on a window (NSAppearance.h: their names are for matching only,
// appearanceNamed: gives nil for them). With it on, the pictures are named -contrast-light, -contrast-dark and -contrast-night; with
// it off, facts.txt says so.
//
// Night Mode is switched on with its command and off again after. Its red is a filter on each window's content (UI/Night.h), which
// a view drawn into a bitmap leaves out: each picture under it is the view drawn, then put through its window's own filters (Core
// Image), over the window's background.
//
// The states first: a capability pill's four, made as Settings makes one, and Sync Activity's sources while it listens (WSJT-X heard,
// a port held by another program, the rest listening) and stopped. Operating Aids in each text size and layout are pictured from
// Operating Aids' checks (looks::aids), where they have lines to show.
//
// Needs:    what the run has left before it: Settings' accounts, Sync Activity's applications and rows, a log open. It runs after
//           Settings' checks of the pages made, since it makes every page.

#import "Harness.h"
#import "Parts.h"

#import <CoreImage/CoreImage.h>

namespace looks {

namespace {

// A view as it shows: its window's background, then the view drawn (all of it, scrolled out of sight or not) through the content
// filters of the nearest view that has any (Night Mode's, on the window's content).
NSBitmapImageRep *pictureOf(NSView *v) {
    [v layoutSubtreeIfNeeded];
    NSBitmapImageRep *drawn = [v bitmapImageRepForCachingDisplayInRect:v.bounds];
    if (!drawn) return nil;
    [v cacheDisplayInRect:v.bounds toBitmapImageRep:drawn];
    NSArray<CIFilter *> *filters = nil;
    for (NSView *u = v; u && !filters.count; u = u.superview) filters = u.contentFilters;
    NSBitmapImageRep *content = drawn;
    if (filters.count) {
        CIImage *image = [[CIImage alloc] initWithBitmapImageRep:drawn];
        for (CIFilter *f in filters) {
            CIFilter *each = [f copy];
            [each setValue:image forKey:kCIInputImageKey];
            image = each.outputImage;
        }
        content = [[NSBitmapImageRep alloc] initWithCIImage:image];
        content.size = drawn.size;
    }
    NSBitmapImageRep *out = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL
                                                                    pixelsWide:drawn.pixelsWide
                                                                    pixelsHigh:drawn.pixelsHigh
                                                                 bitsPerSample:8
                                                               samplesPerPixel:4
                                                                      hasAlpha:YES
                                                                      isPlanar:NO
                                                                colorSpaceName:NSCalibratedRGBColorSpace
                                                                   bytesPerRow:0
                                                                  bitsPerPixel:0];
    out.size = drawn.size;
    NSRect all = NSMakeRect(0, 0, drawn.size.width, drawn.size.height);
    [NSGraphicsContext saveGraphicsState];
    NSGraphicsContext.currentContext = [NSGraphicsContext graphicsContextWithBitmapImageRep:out];
    [v.effectiveAppearance performAsCurrentDrawingAppearance:^{
        [NSColor.windowBackgroundColor setFill];
        NSRectFill(all);
    }];
    [content drawInRect:all fromRect:NSZeroRect operation:NSCompositingOperationSourceOver fraction:1 respectFlipped:NO hints:nil];
    [NSGraphicsContext restoreGraphicsState];
    return out;
}

// Where the pictures go, and what each was drawn in: set the first time a picture is taken (nothing without ADIFLINT_SNAPSHOT_DIR).
NSString *gOut;
NSMutableString *gFacts;
const char *gPrefix = "";

bool begin() {
    const char *dir = getenv("ADIFLINT_SNAPSHOT_DIR");
    if (!dir) return false;
    if (gOut) return true;
    gOut = [@(dir) stringByAppendingPathComponent:@"looks"];
    [NSFileManager.defaultManager createDirectoryAtPath:gOut withIntermediateDirectories:YES attributes:nil error:nil];
    bool contrast = NSWorkspace.sharedWorkspace.accessibilityDisplayShouldIncreaseContrast;
    gFacts = [NSMutableString stringWithFormat:@"Increase Contrast %s on this Mac%s.\n", contrast ? "is" : "is not",
                                               contrast ? ": the pictures are named -contrast" : ": no picture with it"];
    gPrefix = contrast ? "-contrast" : "";
    return true;
}

// A view pictured in a look: the window's appearance set for light and dark (and put back); under Night Mode, as Night Mode left it.
void save(NSWindow *w, NSView *v, const std::string &name, const char *look) {
    bool night = !std::strcmp(look, "night");
    NSAppearance *was = w.appearance;
    if (!night && w) w.appearance = [NSAppearance appearanceNamed:!std::strcmp(look, "light") ? NSAppearanceNameAqua : NSAppearanceNameDarkAqua];
    [w displayIfNeeded];
    NSBitmapImageRep *picture = v ? pictureOf(v) : nil;
    NSString *file = [NSString stringWithFormat:@"%s%s-%s.png", name.c_str(), gPrefix, look];
    if (picture) [[picture representationUsingType:NSBitmapImageFileTypePNG properties:@{}] writeToFile:[gOut stringByAppendingPathComponent:file]
                                                                                              atomically:YES];
    NSUInteger filters = 0;  // Night Mode's, on the nearest view that has any
    for (NSView *u = v; u && !filters; u = u.superview) filters = u.contentFilters.count;
    [gFacts appendFormat:@"%@: %@%@\n", file, picture ? v.effectiveAppearance.name : @"not shown",
                         night && picture ? [NSString stringWithFormat:@", filters %lu", (unsigned long)filters] : @""];
    if (!night && w) w.appearance = was;
}

// Each look in turn for what shows now, Night Mode on for the last and off again.
void inEachLook(const std::function<void(const char *)> &picture) {
    for (const char *look : {"light", "dark", "night"}) {
        if (!std::strcmp(look, "night")) {
            run("Night Mode");
            pump(1.2);  // each window tinted (Night Mode sweeps every second)
        }
        picture(look);
        if (!std::strcmp(look, "night")) {
            run("Night Mode");
            pump(0.3);
        }
    }
}

// Something to picture: shown (its window and the view pictured; nil when it can't be), and put away again.
struct Shown {
    std::string name;
    std::function<std::pair<NSWindow *, NSView *>()> show;
    std::function<void()> hide;
};

// A panel shown from the Panels menu as a person would (its item's "Show"), and hidden after if it wasn't shown before.
Shown panel(NSString *ident) {
    auto window = [ident]() -> NSWindow * {
        for (NSWindow *w in NSApp.windows)
            if ([w respondsToSelector:NSSelectorFromString(@"panelId")] && [[w valueForKey:@"panelId"] isEqual:ident]) return w;
        return nil;
    };
    auto item = [ident]() {
        NSMenuItem *found = nil;
        std::function<void(NSMenu *)> seek = [&](NSMenu *m) {
            for (NSMenuItem *mi in m.itemArray) {
                if ([mi.identifier isEqualToString:[@"org.nextpad.adiflint.panels." stringByAppendingString:ident]]) found = mi;
                if (mi.submenu && !found) seek(mi.submenu);
            }
        };
        seek(NSApp.mainMenu);
        [found.menu.delegate menuNeedsUpdate:found.menu];
        return found;
    };
    auto shownBefore = std::make_shared<bool>(false);
    return {std::string("panel-") + ident.UTF8String,
            [=]() -> std::pair<NSWindow *, NSView *> {
                NSWindow *w = window();
                *shownBefore = w && panelShown(w);
                if (!*shownBefore)
                    if (NSMenuItem *mi = item(); [mi.title hasPrefix:@"Show"]) [mi.menu performActionForItemAtIndex:[mi.menu indexOfItem:mi]];
                pump(0.5);
                w = window();
                return {w, w && panelShown(w) ? panelView(w) : nil};
            },
            [=]() {
                if (*shownBefore) return;
                if (NSMenuItem *mi = item(); [mi.title hasPrefix:@"Hide"]) [mi.menu performActionForItemAtIndex:[mi.menu indexOfItem:mi]];
                pump(0.2);
            }};
}

// A tool window from its command, titled `title`, put away after if it wasn't showing.
Shown tool(const char *name, const char *command, NSString *title) {
    auto shownBefore = std::make_shared<bool>(false);
    return {name,
            [=]() -> std::pair<NSWindow *, NSView *> {
                NSWindow *w = windowTitled(title);
                *shownBefore = w.visible;
                if (!*shownBefore) run(command);
                pump(0.5);
                w = windowTitled(title);
                return {w, w.visible ? panelView(w) : nil};
            },
            [=]() {
                if (!*shownBefore) [windowTitled(title) orderOut:nil];
            }};
}

// A Settings page, the whole of it.
Shown page(NSString *key) {
    return {std::string("settings-") + key.UTF8String,
            [=]() -> std::pair<NSWindow *, NSView *> {
                showSettingsPage(key);
                pump(0.3);
                return {settingsWindow(), madeSettingsPage(key)};
            },
            [] {}};
}

// A sheet a Settings page opens from its button, cancelled after.
Shown sheet(const char *name, NSString *key, NSString *button) {
    return {name,
            [=]() -> std::pair<NSWindow *, NSView *> {
                showSettingsPage(key);
                pump(0.2);
                NSWindow *sw = settingsWindow();
                [(NSButton *)viewWithIdentifier(sw.contentView, button) performClick:nil];
                pump(0.5);
                return {sw.attachedSheet, sw.attachedSheet.contentView};
            },
            [] {
                NSWindow *sw = settingsWindow();
                if (NSWindow *s = sw.attachedSheet) {
                    [findButton(s.contentView, @"Cancel") performClick:nil];
                    pump(0.2);
                    if (sw.attachedSheet) [sw endSheet:sw.attachedSheet];
                }
                pump(0.1);
            }};
}

// The four states of a capability pill side by side (ready, in use, needs attention, off), made as Settings makes one, in a window
// of their own: Night Mode tints it as it tints every window.
NSWindow *pillStates() {
    NSStackView *row = [NSStackView stackViewWithViews:@[]];
    row.spacing = 8;
    row.edgeInsets = NSEdgeInsetsMake(10, 10, 10, 10);
    for (NSInteger state = 0; state < 4; ++state) {
        NSView *pill = ((NSView * (*)(id, SEL, NSString *, NSString *)) objc_msgSend)(NSClassFromString(@"ADIFCapabilityPill"),
                                                                                   NSSelectorFromString(@"pillWithTitle:symbol:"), @"Upload",
                                                                                   @"arrow.up.circle");
        [pill setValue:@(state) forKey:@"state"];
        [row addArrangedSubview:pill];
    }
    NSWindow *w = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 400, 40) styleMask:NSWindowStyleMaskTitled backing:NSBackingStoreBuffered
                                                  defer:NO];
    w.releasedWhenClosed = NO;
    w.title = @"Pill states";
    w.contentView = row;
    [row layoutSubtreeIfNeeded];
    [w setContentSize:row.fittingSize];
    [w orderFront:nil];
    return w;
}

}  // namespace

#pragma mark - Operating Aids

void aids(NSWindow *w, NSView *v, const std::function<void(NSString *)> &choose) {
    if (!begin() || !w || !v) return;
    NSSize was = w.contentView.frame.size;
    [w setContentSize:NSMakeSize(440, 520)];  // one width before and after a change, so the lines wrap alike
    for (NSString *layout in @[ @"List", @"Cards", @"Status Display" ])
        for (NSString *size in @[ @"Small", @"Medium", @"Large" ]) {
            choose(layout);
            choose(size);
            NSString *name = [NSString stringWithFormat:@"aids-%@-%@", size.lowercaseString,
                                                        [layout.lowercaseString stringByReplacingOccurrencesOfString:@" " withString:@""]];
            inEachLook([&](const char *look) { save(w, v, name.UTF8String, look); });
        }
    choose(@"Small");
    choose(@"List");
    [w setContentSize:was];
}

#pragma mark - The matrix

void matrix() {
    if (!begin()) return;
    bool settingsShown = settingsWindow().visible;
    if (!settingsWindow()) run("Settings...");
    NSString *pageWas = settingsPageShown();

    std::vector<Shown> all;
    for (NSString *p in @[ @"newqso", @"logtable", @"spots", @"contactmap", @"qsodetails", @"aids", @"activity", @"clocks", @"spotsources",
                           @"station", @"mapstyle" ])
        all.push_back(panel(p));
    all.push_back(tool("tool-checklog", "Check Log...", @"Check Log"));
    all.push_back(tool("tool-activationtracker", "Activation Tracker...", @"Activation Tracker"));
    all.push_back(tool("tool-logsummary", "Log Summary...", @"Log Summary"));
    all.push_back(tool("tool-awards", "Awards...", @"Awards"));
    all.push_back({"panel-record",
                   []() -> std::pair<NSWindow *, NSView *> {
                       if (H.panelWindow.contentView != H.panelView || !H.panelView) run("Record Panel");
                       pump(0.3);
                       [H.panelWindow orderFront:nil];
                       return {H.panelWindow, H.panelWindow.contentView == H.panelView ? H.panelView : nil};
                   },
                   [] {
                       run("Record Panel");
                       [H.panelWindow orderOut:nil];
                   }});
    for (NSString *key in settingsSidebarPages()) all.push_back(page(key));
    all.push_back(sheet("sheet-add-account", @"accounts", @"settings.accounts.add"));
    all.push_back(sheet("sheet-add-spot-source", @"spot-sources", @"settings.spots.add"));
    all.push_back(sheet("sheet-add-application", @"applications", @"settings.applications.add"));
    all.push_back(sheet("sheet-add-shortcut", @"general", @"settings.keyboard.add"));

    // The states: a pill's four, and Sync Activity's sources while it listens (WSJT-X heard, the ADIF port held by another program,
    // the rest listening), then stopped. Each in the three looks at once: hearing lasts a minute.
    NSWindow *pills = pillStates();
    inEachLook([&](const char *look) { save(pills, pills.contentView, "states-pills", look); });
    [pills orderOut:nil];
    if (!windowTitled(@"Sync Activity").visible) run("Sync Activity...");
    NSWindow *mw = windowTitled(@"Sync Activity");
    NSView *strip = viewWithIdentifier(mw.contentView, @"activity.source.all").superview;
    if (strip && findButton(mw.contentView, @"Start")) {
        const int base = 47000 + (int)(getpid() % 500) * 5;  // as SyncActivity.capture set its applications' ports
        setenv("ADIFLINT_TEST_PORTS", std::to_string(base).c_str(), 1);
        int blocker = socket(AF_INET, SOCK_DGRAM, 0);
        sockaddr_in a{};
        a.sin_len = sizeof a;
        a.sin_family = AF_INET;
        a.sin_port = htons((uint16_t)(base + 1));
        a.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
        bind(blocker, (sockaddr *)&a, sizeof a);
        [findButton(mw.contentView, @"Start") performClick:nil];
        pump(0.3);
        std::string heartbeat = wsjtxMessage(0);  // Heartbeat: its schema, version and revision
        bigEndian(heartbeat, 3, 4);
        heartbeat += qString("2.7.0") + qString("");
        sendUdp(base, heartbeat);
        pump(0.5);
        inEachLook([&](const char *look) { save(mw, strip, "states-sources", look); });
        [findButton(mw.contentView, @"Stop") performClick:nil];
        pump(0.3);
        close(blocker);
        unsetenv("ADIFLINT_TEST_PORTS");
        inEachLook([&](const char *look) { save(mw, strip, "states-sources-stopped", look); });
    } else {
        [gFacts appendString:@"Sync Activity: no sources to picture\n"];
    }

    for (const char *look : {"light", "dark", "night"}) {
        bool night = !std::strcmp(look, "night");
        if (night) {
            run("Night Mode");
            pump(1.2);  // each window tinted, those shown since too (Night Mode sweeps every second)
        }
        for (const Shown &s : all) {
            auto [w, v] = s.show();
            if (night) pump(1.2);
            save(w, v, s.name, look);
            s.hide();
        }
        if (night) {
            run("Night Mode");
            pump(0.3);
        }
    }
    if (pageWas) showSettingsPage(pageWas);
    if (!settingsShown) closeSettings();
    [gFacts writeToFile:[gOut stringByAppendingPathComponent:@"facts.txt"] atomically:YES encoding:NSUTF8StringEncoding error:nil];
}

}  // namespace looks
