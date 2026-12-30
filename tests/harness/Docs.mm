// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The documentation's pictures: each a scene, the plugin's window as the window server shows it, title bar and toolbar included, on the
// made-up log and spots of tools/docs_sample.py. The scene's settings are written before the plugin reads them; its steps then do what
// a person would.
//
// Modes:    the docs mode alone (ADIFLINT_TEST_DOCS, the scene's name), its ini seeded first (seedIni).
// Env:      ADIFLINT_SNAPSHOT_DIR, where the picture goes; ADIFLINT_DOCS_DATA, a folder with the downloaded data
//           of the street-level scenes (downloads()).
// See:      tools/docs-pictures.sh.

#import "Harness.h"
#import "Parts.h"

#import <objc/message.h>
#import <objc/runtime.h>

#include "adif_profiles.h"

#include <dlfcn.h>
#include <fstream>
#include <sstream>

namespace docs {

using namespace interactivemap;

namespace {

NSWindow *one() { return windowIdentified(@"console.window"); }

// The windows drawn as the one in use is (its buttons and toolbar in full colour), while the run never takes the keyboard from the
// person at the Mac: AppKit asks the window, and it says yes.
void drawnAsInUse() {
    for (const char *name : {"isKeyWindow", "isMainWindow", "hasKeyAppearance", "hasMainAppearance", "_hasActiveAppearance", "_hasKeyAppearance", "_hasMainAppearance",
                             "_hasActiveControls"})
        if (Method m = class_getInstanceMethod(NSWindow.class, sel_registerName(name)))
            method_setImplementation(m, imp_implementationWithBlock(^BOOL(NSWindow *w) { return ![w isKindOfClass:NSPanel.class]; }));
    if (Method m = class_getInstanceMethod(NSApplication.class, @selector(isActive))) method_setImplementation(m, imp_implementationWithBlock(^BOOL(id) { return YES; }));
}

void shoot(NSWindow *w, const std::string &name) {
    [w.contentView layoutSubtreeIfNeeded];
    [w.toolbar validateVisibleItems];  // macOS does it after a click or a key; there are none here
    [w display];
    pump(0.8);
    using CaptureFn = CGImageRef (*)(CGRect, CGWindowListOption, CGWindowID, CGWindowImageOption);
    CaptureFn capture = (CaptureFn)dlsym(RTLD_DEFAULT, "CGWindowListCreateImage");
    CGImageRef img = capture && w ? capture(CGRectNull, kCGWindowListOptionIncludingWindow, (CGWindowID)w.windowNumber,
                                            kCGWindowImageBoundsIgnoreFraming | kCGWindowImageBestResolution)
                                  : nullptr;
    CHECK(img, "docs: the picture %s", name.c_str());
    if (!img) return;
    NSBitmapImageRep *rep = [[NSBitmapImageRep alloc] initWithCGImage:img];
    CGImageRelease(img);
    [[rep representationUsingType:NSBitmapImageFileTypePNG properties:@{}]
        writeToFile:[NSString stringWithFormat:@"%s/%s.png", getenv("ADIFLINT_SNAPSHOT_DIR") ?: "/tmp", name.c_str()]
         atomically:YES];
}

void open(const std::string &text, const char *file) {
    H.doc = text;
    H.path = std::string(tmp.UTF8String) + "/" + file;
    notify(NPPN_BUFFERACTIVATED);
    notify(SCN_MODIFIED, 0, 0, SC_MOD_INSERTTEXT);
    pump(0.6);
}

std::string sample(const char *name) {
    std::ifstream in(std::string(argv[2]) + "/" + name);
    return std::string(std::istreambuf_iterator<char>(in), {});
}

NSView *named(NSString *ident) { return viewWithIdentifier(one().contentView, ident); }

void segment(NSSegmentedControl *s, NSInteger i) {
    if (!s || i >= s.segmentCount) return;
    s.selectedSegment = i;
    [s sendAction:s.action to:s.target];
    pump(0.4);
}

// The Map in the window, as the checks' helpers want it.
void mapHere() {
    mapw = one();
    NSMutableArray *all = [NSMutableArray array];
    collect(one().contentView, NSClassFromString(@"ADIFMapView"), all);
    mapView = all.firstObject;
    CHECK(mapView, "docs: the Map");
}

void list(NSInteger tab, NSInteger row = -1) {
    segment((NSSegmentedControl *)named(@"map.list.kind"), tab);
    NSTableView *t = (NSTableView *)named(@"map.list.table");
    waitUntil([&] { return t.numberOfRows > std::max<NSInteger>(row, 0); }, 6);
    if (row >= 0 && row < t.numberOfRows) [t selectRowIndexes:[NSIndexSet indexSetWithIndex:(NSUInteger)row] byExtendingSelection:NO];
    pump(0.4);
}

// The list's row that shows that text, chosen.
void choose(NSString *text) {
    NSTableView *t = (NSTableView *)named(@"map.list.table");
    for (NSInteger r = 0; r < t.numberOfRows; ++r)
        for (NSTableColumn *c in t.tableColumns)
            if ([cell(t, r, c.identifier) isEqualToString:text]) {
                [t scrollRowToVisible:std::min(r + 2, t.numberOfRows - 1)];
                [t selectRowIndexes:[NSIndexSet indexSetWithIndex:(NSUInteger)r] byExtendingSelection:NO];
                pump(0.6);
                return;
            }
    CHECK(false, "docs: a row with %s", text.UTF8String);
}

void type(NSWindow *q, NSString *field, NSString *text) {
    qsoControl(q, field).stringValue = text;
    [[NSNotificationCenter defaultCenter] postNotificationName:NSControlTextDidChangeNotification object:qsoControl(q, field)];
}

// A view, its window this high (points): a map of the whole world is twice as wide as high, and a higher window has only sea under it.
void show(const char *command, CGFloat height = 940, CGFloat width = 1500) {
    run(command);
    pump(1.2);
    [one() setFrame:NSMakeRect(40, 40, width, height) display:YES];
    pump(0.6);
}

// The downloaded data the street-level scenes show (POTA's park list, park outlines, map regions: public data, no log and no
// settings), copied from ADIFLINT_DOCS_DATA before the plugin asks for it; false without it.
bool downloads() {
    const char *from = getenv("ADIFLINT_DOCS_DATA");
    if (!from) return false;
    for (NSString *part in @[ @"maps", @"parks", @"ADIFLint-pota-parks.csv" ]) {
        NSString *to = [tmp stringByAppendingPathComponent:part];
        [NSFileManager.defaultManager removeItemAtPath:to error:nil];
        [NSFileManager.defaultManager copyItemAtPath:[@(from) stringByAppendingPathComponent:part] toPath:to error:nil];
    }
    return true;
}

void centerOn(double lon, double lat) {
    SEL sel = NSSelectorFromString(@"centerOnLon:lat:");
    if (![mapView respondsToSelector:sel]) return;
    ((void (*)(id, SEL, double, double))objc_msgSend)(mapView, sel, lon, lat);
    pump(0.6);
}

// The moment `minutes` ago, in UTC, as `format` (strftime's) says it.
std::string ago(int minutes, const char *format) {
    const time_t t = time(nullptr) - minutes * 60;
    char out[40];
    return std::string(out, std::strftime(out, sizeof out, format, gmtime(&t)));
}

// The QSOs other programs log, each sent as that program sends it, to the run's own loopback ports.
void programsLog(int base) {
    struct Heard {
        const char *program, *call, *band, *mhz, *mode;
        int ago;
    };
    const Heard heard[] = {{"WSJT-X", "K4RNB", "20m", "14.075310", "FT8", 41},     {"WSJT-X", "EA4GKT", "20m", "14.075842", "FT8", 37},
                           {"JS8Call", "N7WQD", "40m", "7.078000", "JS8", 30},      {"N1MM", "W3LTR", "20m", "14.037000", "CW", 22},
                           {"N1MM", "VE3PLK", "20m", "14.037000", "CW", 20},        {"GridTracker", "PY2RDS", "15m", "21.074000", "FT8", 14},
                           {"MacLoggerDX", "KB9TNW", "40m", "7.185000", "SSB", 8},  {"WSJT-X", "JA1QPC", "15m", "21.075120", "FT8", 3},
                           {"WSJT-X", "JA1QPC", "15m", "21.075120", "FT8", 3}};
    for (const Heard &h : heard) {
        const std::string p = h.program, day = ago(h.ago, "%Y%m%d"), at = ago(h.ago, "%H%M%S"), mode = p == "JS8Call" ? "MFSK" : h.mode;
        auto field = [](const char *name, const std::string &v) { return "<" + std::string(name) + ":" + std::to_string(v.size()) + ">" + v + " "; };
        const std::string adif = field("call", h.call) + field("qso_date", day) + field("time_on", at) + field("band", h.band) + field("freq", h.mhz) +
                                 field("mode", mode) + (p == "JS8Call" ? field("submode", "JS8") : "") + "<eor>";
        if (p == "WSJT-X")
            sendUdp(base, wsjtxMessage(12) + qString("\n<adif_ver:5>3.1.0\n<programid:6>WSJT-X\n<EOH>\n" + adif));
        else if (p == "JS8Call")
            sendUdp(base, "{\"type\":\"LOG.QSO\",\"value\":\"" + adif + "\",\"params\":{}}");
        else if (p == "N1MM")
            sendUdp(base + 2, "<?xml version=\"1.0\" encoding=\"utf-8\"?>\n<contactinfo><app>N1MM</app><timestamp>" + ago(h.ago, "%Y-%m-%d %H:%M:%S") +
                                  "</timestamp><mycall>KW9D</mycall><band>14</band><rxfreq>1403700</rxfreq><txfreq>1403700</txfreq><mode>CW</mode><call>" +
                                  h.call + "</call><snt>599</snt><rcv>599</rcv><ID>" + h.call + "</ID></contactinfo>");
        else if (p == "GridTracker")
            CHECK(sendTcp(base + 3, "ver\rdb add {CALL=\"" + std::string(h.call) + "\" QSO_DATE=\"" + day + "\" TIME_ON=\"" + at +
                                        "\" FREQ=\"21074000\" MODE=\"FT8\" }\rexit\r"),
                  "docs: GridTracker's port");
        else
            sendUdp(base + 4, "[Log Report:Call:" + std::string(h.call) + ", RxMHz:7.18500, TxMHz:7.18500, Band:40M, Mode:SSB, Power:100, dxcc_num:291, "
                                  "logged_time:" + ago(h.ago, "%Y-%m-%d %H:%M:%S") + " +0000, dxcc_string:United States]");
        pump(1.1);
    }
}

// The run's own ports, never the programs' real ones: another copy of Nextpad++ may be listening there, to the real programs.
int ownPorts() {
    const int base = 47000 + (int)(getpid() % 500) * 5;
    setenv("ADIFLINT_TEST_PORTS", std::to_string(base).c_str(), 1);
    return base;
}

// The window's labels as a reader's would be: a home folder for the run's, KW9D for the stand-in accounts' TEST, and the programs' own
// ports for the run's (from `base`, 0 none).
void asAReaders(NSWindow *w, int base = 0) {
    NSMutableArray *labels = [NSMutableArray array];
    collect(w.contentView, NSTextField.class, labels);
    const int usual[] = {2237, 2333, 12060, 52001, 9932};
    for (NSTextField *label in labels) {
        NSString *was = label.stringValue, *now = was;
        if ([now hasPrefix:tmp]) now = [@"/Users/kw9d/Documents" stringByAppendingString:[now substringFromIndex:tmp.length]];
        if ([now isEqualToString:@"TEST"] || [now hasPrefix:@"TEST ("]) now = [@"KW9D" stringByAppendingString:[now substringFromIndex:4]];
        for (int i = 0; base && i < 5; ++i)
            now = [now stringByReplacingOccurrencesOfString:@(std::to_string(base + i).c_str()) withString:@(std::to_string(usual[i]).c_str())];
        if (![now isEqualToString:was]) label.stringValue = now;
    }
}

// A page of Settings', the card with that identifier open.
void settingsPage(NSString *key, NSString *card = nil) {
    run("Settings...");
    showSettingsPage(key);
    pump(0.5);
    NSView *v = card ? viewWithIdentifier(settingsWindow().contentView, card) : nil;
    CHECK(!card || v, "docs: Settings' card %s", card.UTF8String);
    if (v) ((void (*)(id, SEL, BOOL))objc_msgSend)(v, NSSelectorFromString(@"setExpanded:"), YES);
    pump(0.8);
}

// Start Activation filled in for these parks, its log in the run's folder.
NSWindow *activationFor(NSString *parks) {
    run("Start Activation...");
    NSWindow *aw = windowTitled(@"Start Activation");
    NSMutableArray *fields = [NSMutableArray array];
    collect(aw.contentView, NSTextField.class, fields);
    for (NSTextField *f in fields)
        if ([f.placeholderString hasPrefix:@"e.g. US-7929"]) {
            f.stringValue = parks;
            [[NSNotificationCenter defaultCenter] postNotificationName:NSControlTextDidChangeNotification object:f];
        }
    setenv("ADIFLINT_TEST_FOLDER", tmp.UTF8String, 1);
    [findButton(aw.contentView, @"Choose…") performClick:nil];
    unsetenv("ADIFLINT_TEST_FOLDER");
    pump(0.3);
    return aw;
}

struct Scene {
    const char *name, *ini;  // its file's name, and its settings
    void (*steps)();
};

const char *const kMap = "mapSatellites=0\n";
const char *const kPrograms =
    "applications=a1,a2,a3,a4,a5\napplicationsMoved=1\napplication.a1.kind=wsjtx\napplication.a2.kind=js8call\napplication.a3.kind=n1mm\n"
    "application.a4.kind=gridtracker\napplication.a5.kind=maclogger\n";
const CGFloat kLow = 790;

const Scene kScenes[] = {
    {"world-map", "mapListKind=4\n", [] {
         show("World Map", kLow), mapHere();
         list(4, 3);
     }},
    {"map-on-the-air", "", [] {
         show("World Map", kLow), mapHere();
         segment((NSSegmentedControl *)viewWithIdentifier(one().contentView.superview, @"map.workflow"), 1);
         list(3);
         choose(@"9H1XYZ");
     }},
    {"map-globe", "mapProjection=3\nmapColorBy=1\nmapContacts=1\nmapPaths=1\nmapSquares=0\nmapDxcc=0\nmapGrid=0\nmapShowPota=0\nmapLineWidth=0\nmapListKind=1\n", [] {
         show("World Map"), mapHere();
     }},
    {"map-states", "mapSquares=0\nmapGrid=0\nmapDxcc=0\nmapShowPota=0\nmapShowStates=1\nmapUsStates=1\nmapListKind=4\nmapQuickView=4\n", [] {
         show("World Map"), mapHere();
         showBox(-127, 23, -65, 51);
     }},
    {"map-satellites", "mapProjection=3\nmapSatellites=1\nmapSquares=0\nmapDxcc=0\nmapGrid=0\nmapShowPota=0\nmapMine=1\n", [] {
         show("World Map"), mapHere();
         waitUntil([] { return ((NSSegmentedControl *)named(@"map.list.kind")).segmentCount > 7; }, 10);
         CHECK(chooseSatellite("ISS"), "docs: the ISS chosen");
         zoomMap(0.8);
         [findButton(one().contentView, @"Center") performClick:nil];
         pump(1);
     }},
    {"map-satellites-all", "mapProjection=3\nmapSatellites=1\nmapSquares=0\nmapDxcc=0\nmapGrid=0\nmapShowPota=0\nmapLegend=0\nmapFilterSatelliteState=active\n", [] {
         show("World Map"), mapHere();
         waitUntil([] { return ((NSSegmentedControl *)named(@"map.list.kind")).segmentCount > 7; }, 10);
         list(7, 0);  // the one up now, or the next
         centerOn(-95, 30);
         zoomMap(0.72);
         pump(1);
     }},
    {"map-propagation", "mapSquares=0\nmapDxcc=0\nmapGrid=0\nmapShowPota=0\nmapBeacons=1\nmapSolar=1\nmapDayNight=1\nmapGreyLine=1\nmapTerrain=1\nmapListKind=4\n", [] {
         show("World Map", kLow), mapHere();
         pump(1.5);
     }},
    {"map-live-globe", "mapProjection=3\nmapLegend=0\n", [] {
         show("World Map"), mapHere();
         segment((NSSegmentedControl *)viewWithIdentifier(one().contentView.superview, @"map.workflow"), 1);
         [findButton(one().contentView, @"Lines from the spotters") performClick:nil];
         list(3);
         choose(@"9H1XYZ");
         centerOn(-48, 34);
     }},
    {"map-night", "nightMode=1\nmapLegend=0\n", [] {
         show("World Map", kLow), mapHere();
         segment((NSSegmentedControl *)viewWithIdentifier(one().contentView.superview, @"map.workflow"), 1);
         list(3);
         choose(@"9H1XYZ");
     }},
    {"map-streets", "mapContacts=1\nmapSquares=0\nmapDxcc=0\nmapGrid=0\nmapShowPota=0\nmapLegend=0\nmapListKind=4\n", [] {
         if (!downloads()) return;
         show("World Map"), mapHere();
         showBox(-89.6625, 39.795, -89.6465, 39.803);  // the State Capitol in Springfield, Illinois
         zoomMap(300);
         pump(3);
     }},
    {"map-parks", "mapSquares=0\nmapDxcc=0\nmapGrid=0\nmapShowPota=1\nmapPota=1\nmapListKind=2\n", [] {
         if (!downloads()) return;
         show("World Map"), mapHere();
         showBox(-89.06, 41.27, -88.88, 41.345);  // Starved Rock, Matthiessen and Buffalo Rock, Illinois
         zoomMap(20);
         pump(3);
         list(2);
         choose(@"US-1009");
     }},
    {"settings-regions", "", [] {
         if (!downloads()) return;
         run("Settings...");
         openSettingsGroup(settingsWindow(), @"settings.mapdetail");
         pump(1);
         NSView *section = viewWithIdentifier(settingsWindow().contentView, @"settings.mapdetail");
         NSPopUpButton *region = (NSPopUpButton *)viewWithIdentifier(section, @"settings.mapdetail.region");
         [region selectItemAtIndex:[region indexOfItemWithRepresentedObject:@"state:IL"]];
         [section scrollRectToVisible:section.bounds];
     }},
    {"operating", "mapLegend=0\n", [] {
         show("Operating", 940, 1640), mapHere();
         segment((NSSegmentedControl *)named(@"map.workflow"), 1);
         for (NSString *pane in @[ @"map.sidebar.toggle", @"map.selected.toggle" ]) [(NSButton *)named(pane) performClick:nil];
         pump(2.5);
         if (NSWindow *q = qsoWindow()) type(q, @"CALL", @"3B8XYZ"), type(q, @"FREQ", @"14.037"), type(q, @"MODE", @"CW");
         pump(3);
     }},
    {"logbook", "", [] {
         show("Logbook");
         if (NSTableView *t = findTable(panelView(windowTitled(@"Log Table")))) {
             [t scrollRowToVisible:t.numberOfRows - 1];
             [t selectRowIndexes:[NSIndexSet indexSetWithIndex:(NSUInteger)t.numberOfRows - 2] byExtendingSelection:NO];
         }
         pump(0.8);
     }},
    {"logbook-summary", "", [] {
         show("Logbook");
         clickToolbarItem(one(), @"log.toolbar.summary");
         pump(1);
     }},
    {"logbook-awards", "", [] {
         show("Logbook");
         clickToolbarItem(one(), @"log.toolbar.awards");
         pump(1);
     }},
    {"activation", "", [] {
         NSWindow *aw = activationFor(@"US-1000");  // Illinois Beach State Park
         [findButton(aw.contentView, @"Start") performClick:nil];
         pump(0.8);
         [one() setFrame:NSMakeRect(40, 40, 1500, 940) display:YES];
         NSWindow *q = qsoWindow();
         type(q, @"MY_GRIDSQUARE", @"EN62ck");
         const char *const worked[] = {"K8LMR", "W4TQB", "N3PWD", "VE3KSJ", "W0GHT", "K2RVA", "N5DLE", "W1CMY"};
         for (const char *c : worked) {
             type(q, @"CALL", @(c)), type(q, @"BAND", @"20m"), type(q, @"MODE", @"CW");
             pump(0.2);
             [findButton(panelView(q), @"Log QSO") performClick:nil];
             pump(0.3);
         }
         type(q, @"CALL", @"DL5XYZ"), type(q, @"FREQ", @"14.062");
         pump(3);
     }},
    {"uploads", "", [] {
         open(sample("uploads.adi"), "KW9D.adi");
         run("Uploads & Confirmations...");
         NSWindow *w = windowTitled(@"Uploads & Confirmations");
         [w setContentSize:NSMakeSize(1000, 430)];
         [findTable(w.contentView) selectRowIndexes:[NSIndexSet indexSetWithIndex:0] byExtendingSelection:NO];
         pump(0.8);
     }},
    {"sync-activity", kPrograms, [] {
         const int base = ownPorts();
         run("Sync Activity...");
         NSWindow *w = windowTitled(@"Sync Activity");
         [w setContentSize:NSMakeSize(1000, 560)];
         [findButton(w.contentView, @"Use the Open Log") performClick:nil];
         [findButton(w.contentView, @"Start") performClick:nil];
         pump(0.5);
         programsLog(base);
         asAReaders(w, base);
     }},
    {"spot-sources",
     "spotsPsk=1\nspotsClubsotaAdded=1\nspotsClustersMoved=1\nspotsClusterIds=c1,c2\nspotsCluster.c1.name=W3LPL\nspotsCluster.c1.host=w3lpl.net\n"
     "spotsCluster.c1.port=7373\nspotsCluster.c2.name=AE5E\nspotsCluster.c2.host=dxspots.com\nspotsCluster.c2.port=7300\n", [] {
         // Settings alone: a node is connected to only while the Map or Spots shows spots, and neither opens here.
         run("Settings...");
         openSettingsGroup(settingsWindow(), @"settings.spots");
         pump(1);
     }},
    {"settings-applications", kPrograms, [] {
         const int base = ownPorts();
         run("Sync Activity...");
         NSWindow *w = windowTitled(@"Sync Activity");
         [findButton(w.contentView, @"Use the Open Log") performClick:nil];
         [findButton(w.contentView, @"Start") performClick:nil];
         pump(0.5);
         settingsPage(@"applications", @"settings.apps.card.app.a1");
         asAReaders(settingsWindow(), base);
     }},
    {"settings-sync",
     "applications=a1\napplicationsMoved=1\napplication.a1.kind=wsjtx\nsyncPipelines=p1\nsync.p1.name=Everything I log\nsync.p1.sourceCount=1\nsync.p1.source.0=a1\n"
     "sync.p1.stepCount=2\nsync.p1.step.0=station\nsync.p1.step.1=country\nsync.p1.to=3\nsync.p1.to.0.kind=log\n"
     "sync.p1.to.0.target=/Users/kw9d/Documents/KW9D.adi\nsync.p1.to.1.kind=account\nsync.p1.to.1.target=qrz-logbook\nsync.p1.to.1.timing=as-logged\n"
     "sync.p1.to.1.hold=5\nsync.p1.to.2.kind=account\nsync.p1.to.2.target=clublog\nsync.p1.to.2.timing=as-logged\n",
     [] { settingsPage(@"sync", @"settings.sync.card.sync.p1"); }},
    {"settings-accounts", "", [] { settingsPage(@"accounts"), asAReaders(settingsWindow()); }},
    {"settings-station", "", [] { settingsPage(@"station"); }},
    {"settings-general", "", [] { settingsPage(@"general"); }},
    {"import-lotw", "", [] {
         open(sample("uploads.adi"), "KW9D.adi");
         run("Import from LoTW...");
         NSWindow *w = windowTitled(@"Import from LoTW");
         [findButton(w.contentView, @"Download") performClick:nil];
         CHECK(waitUntil([&] { return tableRows(findTable(w.contentView)) > 3; }, 10), "docs: LoTW's QSOs");
         [w setContentSize:NSMakeSize(1000, 480)];
         pump(0.5);
         asAReaders(w);
     }},
    {"spots-focus", "mapLegend=0\n", [] {
         run("Spots & Hunting...");
         pump(1.2);
         [one() setFrame:NSMakeRect(40, 40, 1640, 1000) display:YES];
         mapHere();
         segment((NSSegmentedControl *)named(@"map.workflow"), 1);
         for (NSString *pane in @[ @"map.sidebar.toggle", @"map.selected.toggle" ]) [(NSButton *)named(pane) performClick:nil];
         pump(2);
         NSTableView *t = findTable(panelView(windowTitled(@"Spots")));
         CHECK(tableRows(t) > 0, "docs: spots in the panel");
         [t selectRowIndexes:[NSIndexSet indexSetWithIndex:0] byExtendingSelection:NO];
         pump(0.5);
         [findButton(one().contentView, @"Use in New QSO") performClick:nil];
         pump(3);
     }},
    {"start-activation", "", [] {
         NSWindow *w = activationFor(@"US-1000, US-4000");
         NSPopUpButton *profile = findPopupWith(w.contentView, @"Portable");
         [profile selectItemWithTitle:@"Portable"];
         [profile sendAction:profile.action to:profile.target];
         pump(0.3);
         asAReaders(w);
     }},
    {"activation-tracker", "", [] {
         open(sample("activation.adi"), "KW9D@US-1000.adi");
         run("Activation Tracker...");
         pump(0.5);
         [windowTitled(@"Activation Tracker") setContentSize:NSMakeSize(860, 300)];
     }},
    {"bulk-edit", "", [] {
         run("Bulk Edit...");
         NSWindow *w = windowTitled(@"Bulk Edit");
         NSMutableArray *combos = [NSMutableArray array], *fields = [NSMutableArray array];
         collect(w.contentView, NSComboBox.class, combos);
         collect(w.contentView, NSTextField.class, fields);
         ((NSComboBox *)combos[0]).stringValue = @"MY_RIG";
         for (NSTextField *f in fields)
             if ([f.placeholderString isEqualToString:@"new value"]) f.stringValue = @"Elecraft K3S";
         [findButton(w.contentView, @"Preview") performClick:nil];
         pump(0.8);
     }},
    {"check-log", "", [] {
         open(sample("try-me.adi"), "try-me.adi");
         run("Check Log...");
         pump(0.8);
     }},
};

// The window a scene shows that isn't the plugin's one window.
NSWindow *shownIn(const Scene &s) {
    const std::map<std::string, NSString *> tools = {
        {"check-log", @"Check Log"},       {"uploads", @"Uploads & Confirmations"},     {"sync-activity", @"Sync Activity"},
        {"import-lotw", @"Import from LoTW"}, {"start-activation", @"Start Activation"}, {"activation-tracker", @"Activation Tracker"},
        {"bulk-edit", @"Bulk Edit"}};
    const std::string name = s.name;
    if (auto t = tools.find(name); t != tools.end()) return windowTitled(t->second);
    return !name.rfind("settings-", 0) || name == "spot-sources" ? settingsWindow() : one();
}

const Scene *asked() {
    for (const Scene &s : kScenes)
        if (!std::strcmp(s.name, getenv("ADIFLINT_TEST_DOCS") ?: "")) return &s;
    return nullptr;
}

}  // namespace

void seedIni() {
    const Scene *s = asked();
    std::string ini = "stationCall=KW9D\nstationGrid=EN52wa\nhuntTicks=DX,POTA\nhuntNeeded=first\nqsoLookup=country\nspotsPsk=0\n" + std::string(kMap) + (s ? s->ini : "");
    for (const char *site : {"QRZ", "LoTW", "EQSL", "EqslInfo", "Dxqso"})
        ini += "lastDownload" + std::string(site) + "=" + ago(26 * 60, "%Y-%m-%d %H:%M UTC") + "\n";
    [@(ini.c_str()) writeToFile:[tmp stringByAppendingPathComponent:@"ADIFLint.ini"] atomically:YES encoding:NSUTF8StringEncoding error:nil];
    if (!s) return;
    const std::string name = s->name;
    if (name != "settings-station" && name != "start-activation") return;
    adif::StationProfile home, portable;
    home.name = "Home", portable.name = "Portable";
    for (adif::StationProfile *p : {&home, &portable}) {
        const bool out = p == &portable;
        p->set("STATION_CALLSIGN", "KW9D"), p->set("MY_GRIDSQUARE", "EN52wa"), p->set("MY_STATE", "IL");
        p->set("MY_RIG", out ? "Elecraft KX2" : "Elecraft K3S"), p->set("MY_ANTENNA", out ? "End-fed half-wave" : "Hexbeam");
        p->set("TX_PWR", out ? "10" : "100"), p->setFact("NAME", "Andy"), p->setFact("QTH", "Zion");
    }
    [@(adif::profilesText({home, portable}, "docs", ago(0, "%Y%m%d %H%M%S")).c_str())
        writeToFile:[tmp stringByAppendingPathComponent:@"ADIFLint-profiles.adi"] atomically:YES encoding:NSUTF8StringEncoding error:nil];
}

void picture() {
    const Scene *s = asked();
    if (!NEED(s, "docs: a scene named %s", getenv("ADIFLINT_TEST_DOCS"))) return;
    drawnAsInUse();
    NSApp.appearance = [NSAppearance appearanceNamed:NSAppearanceNameDarkAqua];
    for (NSWindow *w in [NSApp.windows copy]) [w orderOut:nil];
    open(sample("sample.adi"), "KW9D.adi");
    s->steps();
    if (NSWindow *w = shownIn(*s)) shoot(w, s->name);
}

}  // namespace docs
