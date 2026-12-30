// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The documentation's pictures (ADIFLINT_TEST_DOCS with ADIFLINT_SNAPSHOT_DIR): each window whole, its title bar and toolbar
// included, as the window server shows it, on a sample log. A prototype.

#import "Harness.h"
#import "Parts.h"

#include <dlfcn.h>

namespace interactivemap {

namespace {

NSWindow *one() { return windowIdentified(@"console.window"); }

void shoot(NSWindow *w, const char *name) {
    const char *dir = getenv("ADIFLINT_SNAPSHOT_DIR");
    if (!dir || !w) return;
    [w.contentView layoutSubtreeIfNeeded];
    [w displayIfNeeded];
    pump(0.8);
    using CaptureFn = CGImageRef (*)(CGRect, CGWindowListOption, CGWindowID, CGWindowImageOption);
    static CaptureFn capture = (CaptureFn)dlsym(RTLD_DEFAULT, "CGWindowListCreateImage");
    CGImageRef img = capture ? capture(CGRectNull, kCGWindowListOptionIncludingWindow, (CGWindowID)w.windowNumber,
                                       kCGWindowImageBoundsIgnoreFraming | kCGWindowImageBestResolution) : nullptr;
    CHECK(img != nullptr, "docs: %s captured", name);
    if (!img) return;
    NSBitmapImageRep *rep = [[NSBitmapImageRep alloc] initWithCGImage:img];
    [[rep representationUsingType:NSBitmapImageFileTypePNG properties:@{}] writeToFile:[NSString stringWithFormat:@"%s/%s.png", dir, name] atomically:YES];
    CGImageRelease(img);
}

void view(int i) {
    for (NSToolbarItem *item in one().toolbar.items)
        if ([item.itemIdentifier isEqualToString:@"views.switcher"]) {
            NSSegmentedControl *s = (NSSegmentedControl *)item.view;
            s.selectedSegment = i;
            [s sendAction:s.action to:s.target];
        }
    pump(1);
}

}  // namespace

void docsIni() {
    NSString *ini = @"stationCall=KW9D\nstationGrid=EN52wa\nhuntTicks=DX,POTA,WWFF\nhuntNeeded=first\n";
    [ini writeToFile:[tmp stringByAppendingPathComponent:@"ADIFLint.ini"] atomically:YES encoding:NSUTF8StringEncoding error:nil];
}

void docsWindows() {
    H.doc = demoLog();
    H.path = std::string(tmp.UTF8String) + "/KW9D.adi";
    notify(NPPN_BUFFERACTIVATED);
    notify(SCN_MODIFIED, 0, 0, SC_MOD_INSERTTEXT);
    pump(0.5);
    for (NSWindow *w in [NSApp.windows copy]) if (![w isKindOfClass:NSPanel.class]) [w orderOut:nil];
    for (const char *look : {"dark", "light"}) {
        NSApp.appearance = [NSAppearance appearanceNamed:!std::strcmp(look, "dark") ? NSAppearanceNameDarkAqua : NSAppearanceNameAqua];
        auto name = [&](const char *n) { return std::string(n) + "-" + look; };
        run("World Map");
        pump(1);
        [one() setFrame:NSMakeRect(60, 40, 1600, 980) display:YES];
        shoot(one(), name("world-map").c_str());
        if (NSButton *b = (NSButton *)viewWithIdentifier(one().contentView, @"map.satellites") ?: (NSButton *)viewWithIdentifier(one().contentView, @"map.show.satellites")) {
            NSPopUpButton *p = (NSPopUpButton *)mapControl(@"map.projection");
            setBox(b, true);
            if (p) pick(p, [p itemAtIndex:3].title);
            pump(3);
            shoot(one(), name("satellites").c_str());
            setBox(b, false);
            if (p) pick(p, [p itemAtIndex:0].title);
        }
        run("Spots & Hunting...");
        pump(4);
        if (NSWindow *q = qsoWindow()) {
            qsoControl(q, @"CALL").stringValue = @"DL2XYZ";
            [[NSNotificationCenter defaultCenter] postNotificationName:NSControlTextDidChangeNotification object:qsoControl(q, @"CALL")];
        }
        pump(2);
        shoot(one(), name("operating").c_str());
        view(2);
        shoot(one(), name("logbook").c_str());
        view(3);
        shoot(one(), name("activation").c_str());
    }
}

}  // namespace interactivemap
