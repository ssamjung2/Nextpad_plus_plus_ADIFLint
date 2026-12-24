// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The Interactive Map's checks for VoiceOver (Panels/Map/MapAccessibility.mm), read from the accessibility tree as VoiceOver reads
// it: the map a group named Map, its value the information box; the legend a group of sections (a layer's named by its entry), its
// rows text or checkboxes where the legend drew them, the checkboxes those the legend's actions name, a press turning an entry off as
// a click does and on again; the selection, and what is at a point, named by their layer; the spots' rotor, through every spot in
// view and found by its call, a press choosing one as a click does; the floating controls and the toolbar's items named.
//
// Reached:  from spots() (Spots.mm), the Map in its own window On the Air with the spots' fixtures, 1A0KM's spot chosen, the legend
//           showing the spots.
// Leaves:   the legend as it was, 1A0KM's spot chosen again.

#import "Harness.h"
#import "Parts.h"

#include <map>
#include <set>

namespace interactivemap {

namespace {

// An element's children, as VoiceOver asks for them.
NSArray *kidsOf(id e) { return NSAccessibilityUnignoredChildren([e accessibilityChildren] ?: @[]); }

// An element as VoiceOver says it: its role, label and value.
std::string said(id e) {
    NSString *s = [NSString stringWithFormat:@"%@ \"%@\" \"%@\"", [e accessibilityRole] ?: @"", [e accessibilityLabel] ?: @"",
                                             [[e accessibilityValue] description] ?: @""];
    return s.UTF8String;
}

// The legend, among the map's children.
id legendElement() {
    for (id c in kidsOf(mapView))
        if ([[c accessibilityRole] isEqualToString:NSAccessibilityGroupRole] && [[c accessibilityLabel] isEqualToString:@"Legend"]) return c;
    return nil;
}

// The legend's checkbox with that name, as the legend reads now.
id legendBox(NSString *name) {
    for (id section in kidsOf(legendElement()))
        for (id row in kidsOf(section))
            if ([[row accessibilityRole] isEqualToString:NSAccessibilityCheckBoxRole] && [[row accessibilityLabel] isEqualToString:name]) return row;
    return nil;
}

// The selection's element, among the map's children ("Selected: ...").
NSString *selectionSaid() {
    for (id c in kidsOf(mapView))
        if ([[[c accessibilityValue] description] hasPrefix:@"Selected: "]) return [[c accessibilityValue] description];
    return @"";
}

// The spots' rotor's next (or previous) item from `from` (nil: from the start or end), those whose call has `filter`.
NSAccessibilityCustomRotorItemResult *rotorStep(NSAccessibilityCustomRotor *rotor, NSAccessibilityCustomRotorItemResult *from, bool next,
                                                NSString *filter = @"") {
    if (!rotor) return nil;
    NSAccessibilityCustomRotorSearchParameters *p = [[NSAccessibilityCustomRotorSearchParameters alloc] init];
    p.currentItem = from;
    p.searchDirection = next ? NSAccessibilityCustomRotorSearchDirectionNext : NSAccessibilityCustomRotorSearchDirectionPrevious;
    p.filterString = filter;
    return [rotor.itemSearchDelegate rotor:rotor resultForSearchParameters:p];
}

}  // namespace

void voiceOver() {
    [mapView display];
    NSWindow *w = mapView.window;
    const NSRect viewOnScreen = [w convertRectToScreen:[mapView convertRect:mapView.bounds toView:nil]];

    // The map: a group named Map, its value the information box.
    NSString *info = [mapView respondsToSelector:@selector(infoText)] ? [mapView performSelector:@selector(infoText)] : @"";
    CHECK(mapView.isAccessibilityElement && [mapView.accessibilityRole isEqualToString:NSAccessibilityGroupRole] &&
              [mapView.accessibilityLabel isEqualToString:@"Map"] && info.length && [[mapView.accessibilityValue description] isEqualToString:info],
          "VoiceOver: the map a group named Map, its value the information box (%s)", said(mapView).c_str());

    // The legend: its sections, each a group named by its layer's entry or its heading; their rows text or checkboxes, each where the
    // legend drew it; the checkboxes those the legend's actions name (Hide while on, Show while off), on as they are.
    std::string sections, wrong;
    std::map<std::string, bool> boxes, actions;
    size_t rows = 0;
    for (id section in kidsOf(legendElement())) {
        sections += std::string(sections.empty() ? "" : ", ") + ([[section accessibilityLabel] UTF8String] ?: "?");
        if (![[section accessibilityRole] isEqualToString:NSAccessibilityGroupRole]) wrong += " a section " + said(section) + ";";
        for (id row in kidsOf(section)) {
            ++rows;
            const bool box = [[row accessibilityRole] isEqualToString:NSAccessibilityCheckBoxRole];
            NSString *name = box ? [row accessibilityLabel] : [[row accessibilityValue] description];
            const NSRect f = [row accessibilityFrame];
            if (!name.length || (!box && ![[row accessibilityRole] isEqualToString:NSAccessibilityStaticTextRole])) wrong += " " + said(row) + ";";
            else if (NSIsEmptyRect(f) || !NSContainsRect(NSInsetRect(viewOnScreen, -1, -1), f)) wrong += " " + said(row) + " not on the legend;";
            if (box && name.length) boxes[name.UTF8String] = [[row accessibilityValue] boolValue];
        }
    }
    for (NSAccessibilityCustomAction *a in mapView.accessibilityCustomActions)
        for (NSString *verb in @[ @"Hide in the legend: ", @"Show in the legend: " ])
            if ([a.name hasPrefix:verb]) actions[[a.name substringFromIndex:verb.length].UTF8String] = [verb hasPrefix:@"Hide"];
    std::string named;
    for (const auto &[name, on] : boxes) named += " " + name + (on ? " (on);" : " (off);");
    CHECK(rows > 0 && sections.find("Spots") != std::string::npos && wrong.empty() && !boxes.empty() && boxes == actions,
          "VoiceOver: the legend's sections (%s), %zu rows, each text or a checkbox where the legend drew it, the checkboxes its actions'"
          "%s%s",
          sections.c_str(), rows, named.c_str(), wrong.c_str());

    // The selection, named by its layer; what is at a point, the same (a button, a press choosing it).
    NSString *selection = selectionSaid();
    id hit = [mapView accessibilityHitTest:[w convertPointToScreen:pointFor(12.43, 41.9)]];
    NSString *hitName = [hit accessibilityLabel] ?: @"";
    CHECK([selection hasPrefix:@"Selected: Spots: "] && [selection containsString:@"1A0KM"] && hit != mapView &&
              [[hit accessibilityRole] isEqualToString:NSAccessibilityButtonRole] && [hitName hasPrefix:@"Spots: "] &&
              [hitName containsString:@"1A0KM"],
          "VoiceOver: the selection and what is at its point named by their layer (%s; %s)", selection.UTF8String, said(hit).c_str());
    {  // a legend row at its own point
        id first = nil;
        for (id section in kidsOf(legendElement()))
            if (!first && kidsOf(section).count) first = kidsOf(section).firstObject;
        const NSRect f = first ? [first accessibilityFrame] : NSZeroRect;
        id there = first ? [mapView accessibilityHitTest:NSMakePoint(NSMidX(f), NSMidY(f))] : nil;
        CHECK(first && there && said(there) == said(first), "VoiceOver: what is at a legend row's point is the row (%s; %s)",
              first ? said(first).c_str() : "none", there ? said(there).c_str() : "none");
    }

    // The spots' rotor: through every spot in view once and to its end, the opportunities first, each named by its layer, its element
    // there once the search is over (a result holds it weakly, so the map must) and the same one when asked again; back again; found by
    // its call; its item's press chooses the spot, as a click does.
    NSArray<NSAccessibilityCustomRotor *> *rotors = mapView.accessibilityCustomRotors;
    NSAccessibilityCustomRotor *rotor = rotors.count == 1 ? rotors.firstObject : nil;
    std::vector<std::string> walked;
    std::set<std::string> different;
    bool spotsNamed = true, held = true;
    for (NSAccessibilityCustomRotorItemResult *r = nil; walked.size() < 500;) {
        @autoreleasepool {  // what nothing keeps is gone by the next step
            r = rotorStep(rotor, r, true);
        }
        if (!r) break;
        walked.push_back(r.customLabel.UTF8String ?: "");
        different.insert(walked.back());
        spotsNamed = spotsNamed && [r.customLabel hasPrefix:@"Spots: "];
        held = held && r.targetElement;
    }
    NSAccessibilityCustomRotorItemResult *first = rotorStep(rotor, nil, true), *second = first ? rotorStep(rotor, first, true) : nil;
    NSAccessibilityCustomRotorItemResult *back = second ? rotorStep(rotor, second, false) : nil;
    NSAccessibilityCustomRotorItemResult *found = rotorStep(rotor, nil, true, @"1a0km");
    bool pressed = second && [second.targetElement respondsToSelector:@selector(accessibilityPerformPress)] &&
                   [(id)second.targetElement accessibilityPerformPress];
    NSString *chosen = selectionSaid();
    CHECK(rotor && [rotor.label isEqualToString:@"Spots"] && walked.size() > 1 && different.size() == walked.size() && spotsNamed && held &&
              back.targetElement && back.targetElement == first.targetElement && [back.customLabel isEqualToString:first.customLabel] &&
              [found.customLabel containsString:@"1A0KM"] && pressed &&
              [chosen isEqualToString:[@"Selected: " stringByAppendingString:second.customLabel ?: @"-"]],
          "VoiceOver: the spots' rotor, through the %zu spots in view (%zu different, their elements %s; first %s), back, found by its call "
          "(%s), its item's press choosing the spot (%s)",
          walked.size(), different.size(), held ? "kept" : "gone", walked.empty() ? "none" : walked[0].c_str(),
          found.customLabel.UTF8String ?: "none", chosen.UTF8String);

    // A checkbox's press turns its entry off, as a click does, and on again.
    NSString *entry = nil;
    for (const auto &[name, on] : boxes)
        if (on && !entry) entry = @(name.c_str());
    auto boxOn = [&] {
        [mapView display];
        return [[legendBox(entry) accessibilityValue] boolValue];
    };
    bool off = entry && [legendBox(entry) accessibilityPerformPress] && waitUntil([&] { return !boxOn(); }, 5);
    bool on = off && [legendBox(entry) accessibilityPerformPress] && waitUntil([&] { return boxOn(); }, 5);
    CHECK(off && on, "VoiceOver: the legend's %s checkbox pressed turns it off, as a click does, and again on", entry.UTF8String ?: "(none on)");

    // Image-only controls named: the floating controls; the toolbar's items, with their palette's names.
    std::string unnamed;
    NSMutableArray *buttons = [NSMutableArray array], *segmented = [NSMutableArray array];
    collect(mapControl(@"map.nav"), NSButton.class, buttons);
    for (NSToolbarItem *item in w.toolbar.items) {
        if ([item.itemIdentifier isEqualToString:NSToolbarFlexibleSpaceItemIdentifier] ||
            [item.itemIdentifier isEqualToString:NSToolbarSpaceItemIdentifier])
            continue;  // a space, with nothing to say
        if (!item.label.length || !item.paletteLabel.length) unnamed += std::string(" ") + item.itemIdentifier.UTF8String + " (its labels);";
        if (item.view) collect(item.view, NSButton.class, buttons), collect(item.view, NSSegmentedControl.class, segmented);
    }
    for (NSButton *b in buttons)
        if (b.image && !b.title.length && !b.accessibilityLabel.length) unnamed += std::string(" ") + (b.identifier.UTF8String ?: "?") + ";";
    for (NSSegmentedControl *s in segmented)
        for (NSInteger i = 0; i < s.segmentCount; ++i)
            if (![s labelForSegment:i].length && ![s imageForSegment:i].accessibilityDescription.length)
                unnamed += std::string(" ") + (s.identifier.UTF8String ?: "?") + " " + std::to_string(i) + ";";
    CHECK(w.toolbar.items.count && buttons.count && unnamed.empty(),
          "VoiceOver: the floating controls and the toolbar's %ld items named, each image-only control too (%lu buttons;%s)",
          (long)w.toolbar.items.count, (unsigned long)buttons.count, unnamed.c_str());

    // 1A0KM's spot chosen again, as spots() had it, for its checks after these.
    [mapView mouseDown:mouse(NSEventTypeLeftMouseDown, pointFor(12.43, 41.9), 1)];
    [mapView mouseUp:mouse(NSEventTypeLeftMouseUp, pointFor(12.43, 41.9), 1)];
}

}  // namespace interactivemap
