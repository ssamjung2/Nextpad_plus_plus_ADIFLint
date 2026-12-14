// SPDX-License-Identifier: GPL-3.0-or-later

// The contact in New QSO on the maps: where it is, as its details come in (its country, the callbook's grid, a park, a grid or a
// LAT and LON typed), the same on every map that shows it.
//
// Mode:     ADIFLINT_TEST_CONTACT_ON_MAP, the test host_harness_contact_on_map: a run of its own, with its own ini.
// Fixtures: W0TEST (made up) at home in Denver in the stand-in QRZ.com; POTA's test parks, as if downloaded.

#import "Harness.h"
#import "Parts.h"

namespace contactonmap {

void seedIni() {  // a station in Illinois, New QSO looking calls up with QRZ.com; POTA's park list, as if downloaded
    [@"stationGrid=EN52wa\nstationCall=W9BEN\nqsoLookup=qrz\n" writeToFile:[tmp stringByAppendingPathComponent:@"ADIFLint.ini"] atomically:YES
                                                                  encoding:NSUTF8StringEncoding
                                                                     error:nil];
    [NSFileManager.defaultManager copyItemAtPath:[@(argv[2]) stringByAppendingPathComponent:@"pota/all_parks_ext.csv"]
                                          toPath:[tmp stringByAppendingPathComponent:@"ADIFLint-pota-parks.csv"]
                                           error:nil];
}

#pragma mark - New QSO, typed in

// A log whose last record has the fields that say where a contact is, so New QSO has a row for each.
static const char *const kLog = "log\n<ADIF_VER:5>3.1.8\n<EOH>\n"
                                "<CALL:5>K1ABC <QSO_DATE:8>20261010 <TIME_ON:4>1200 <BAND:3>20m <MODE:2>CW <GRIDSQUARE:6>FN42aa <LAT:11>N042 01.000 "
                                "<LON:11>W071 57.000 <SIG:4>POTA <SIG_INFO:7>US-2001 <EOR>\n";

static NSWindow *qw;  // New QSO

// New QSO on that log, its rows empty.
static void openNewQso() {
    H.doc = kLog;
    H.path = std::string(tmp.UTF8String) + "/contact.adi";
    H.pos = (intptr_t)H.doc.size();
    notify(NPPN_BUFFERACTIVATED);
    notify(SCN_MODIFIED, 0, 0, SC_MOD_INSERTTEXT);
    pump(0.3);
    run("New QSO...");
    qw = qsoWindow();
}

// A field's whole value, as after its last key.
static void enter(NSString *field, NSString *value) {
    NSTextField *f = qsoControl(qw, field);
    f.stringValue = value;
    [NSNotificationCenter.defaultCenter postNotificationName:NSControlTextDidChangeNotification object:f];
}

// What the Static Map says of the contact now, drawn: its caption up to the way there.
static std::string staticMapSays(NSWindow *w) {
    [w.contentView display];
    NSString *caption = w.contentView.toolTip ?: @"";
    NSArray<NSString *> *parts = [caption componentsSeparatedByString:@"  ·  "];
    if (parts.count > 1 && [parts.lastObject containsString:@" at "]) parts = [parts subarrayWithRange:NSMakeRange(0, parts.count - 1)];
    return [parts componentsJoinedByString:@" · "].UTF8String;
}

#pragma mark - The Static Map

void staticMap() {
    openNewQso();
    NSWindow *map = showPanel(@"contactmap", @"Static Map");
    CHECK(qw && map && qsoControl(qw, @"SIG_INFO") && qsoControl(qw, @"LAT"), "New QSO with the fields that place a contact, and the Static Map");
    if (!qw || !map) return;
    auto waitFor = [&](const std::string &said) { return waitUntil([&] { return staticMapSays(map) == said; }, 5); };

    enter(@"CALL", @"W0TEST");
    const std::string country = staticMapSays(map);
    CHECK(country == "Approximate home location: United States", "a call typed: its country, roughly, at once: %s", country.c_str());
    CHECK(waitFor("W0TEST · DM79ms") || staticMapSays(map) == "W0TEST · 39.75°, -104.96°",
          "looked up: the callbook's place: %s", staticMapSays(map).c_str());
    const std::string gridHeld = qsoControl(qw, @"GRIDSQUARE").stringValue.UTF8String, latHeld = qsoControl(qw, @"LAT").stringValue.UTF8String;
    enter(@"SIG_INFO", @"US-1234");
    CHECK(gridHeld == "DM79ms" && !latHeld.empty() && staticMapSays(map) == "W0TEST · US-1234",
          "a park typed: the contact is there, though the lookup filled GRIDSQUARE (%s) and LAT (%s) with its home: %s", gridHeld.c_str(), latHeld.c_str(),
          staticMapSays(map).c_str());
    enter(@"SIG_INFO", @"US-2005");
    CHECK(staticMapSays(map).rfind("W0TEST · 39.75", 0) == 0, "a park its list has no place for: the callbook's place: %s", staticMapSays(map).c_str());
    enter(@"SIG_INFO", @"US-1234");
    enter(@"GRIDSQUARE", @"EM28");
    CHECK(staticMapSays(map) == "W0TEST · EM28", "a grid typed over the callbook's: there, the park or not: %s", staticMapSays(map).c_str());
    enter(@"LAT", @"N034 14.074");
    enter(@"LON", @"W112 20.614");
    CHECK(staticMapSays(map) == "W0TEST · 34.23°, -112.34°", "LAT and LON typed, the grid there too: where they say: %s", staticMapSays(map).c_str());

    // Another call: what the lookup filled for the last one, and the form still holds until the next lookup, isn't this one's home.
    for (NSString *f in @[ @"SIG_INFO", @"GRIDSQUARE", @"LAT", @"LON", @"CALL" ]) enter(f, @"");
    pump(0.8);
    enter(@"CALL", @"W0TEST");
    waitUntil([&] { return staticMapSays(map).rfind("W0TEST", 0) == 0; }, 5);
    enter(@"CALL", @"DL2XYZ");
    CHECK([qsoControl(qw, @"GRIDSQUARE").stringValue isEqualToString:@"DM79ms"] &&
              staticMapSays(map) == "Approximate home location: Fed. Rep. of Germany",
          "another call typed: its country, not the last call's home: %s", staticMapSays(map).c_str());
    enter(@"CALL", @"");
    pump(0.8);
    CHECK(staticMapSays(map) == "A grid square (or LAT and LON) places the contact", "no call: nowhere: %s", staticMapSays(map).c_str());
    [map performClose:nil];
    [qw orderOut:nil];
}

}  // namespace contactonmap
