// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The Map's watch list: the calls, references and DXCC entities you want to know are on the air; the selected panel's Watch, the
// list's editor (a popover) and the header's bell, with the watched stations spotted. Its parts: the list, what Watch watches for
// what is chosen, the editor, a watched spot chosen, the bell and its menu (interface in MapInternal.h).
//
// Settings:     mapWatch, mapWatchSatellites by Services/PassAlerts.h (stored keys: never renamed).
// Identifiers:  map.watch (the editor's content), map.watch.tokens.
// See:          docs/reference/map-on-the-air.md, "The watch list".
#import "Panels/Map/MapInternal.h"
#import "Foundation/L10n.h"
#import "Panels/Map/MapView.h"
#import "Services/Country.h"
#import "Services/IotaGroups.h"
#import "Services/PotaParks.h"
#import "Foundation/PluginHost.h"
#import "Foundation/Strings.h"
#import "UI/Controls.h"
#import "UI/Presenting.h"
#include "adif_enrich.h"
#include "adif_world.h"

#include <algorithm>
#include <set>

using namespace adifhost;

namespace map {

#pragma mark - The watch list

// The watch list's editor: its popover and its tokens, made the first time it is shown.
static struct {
    NSPopover *popover = nil;
    NSTokenField *tokens = nil;
} watchEditor;

std::vector<std::string> watchList() { return adif::watchList(settings::mapWatch.get()); }

bool onWatchList(const std::string &token) {
    std::vector<std::string> list = watchList();
    return !token.empty() && std::find(list.begin(), list.end(), token) != list.end();
}

std::string watchTokenFor(const ADIFMapHit &h) {
    std::string t;
    if (h.kind == ADIFMapHit::Spot && h.index < mw.view.spots.size()) {
        if (!mw.view.spots[h.index].spot.heardMe) t = adif::lookupCall(mw.view.spots[h.index].spot.activator);
    } else if (h.kind == ADIFMapHit::Contact && h.index < mw.view.contacts.size()) {
        for (size_t qi : mw.view.contacts[h.index].qsos) {
            if (qi >= mw.data.qsos.size()) continue;
            std::string c = adif::lookupCall(mw.data.qsos[qi].call);
            if (!t.empty() && c != t) return "";
            t = c;
        }
    } else if (h.kind == ADIFMapHit::Dxcc && h.index < mw.dxcc.size()) {
        t = entityName(mw.dxcc[h.index].dxcc, "");
    } else if (h.kind == ADIFMapHit::Pota && h.index < ADIFPotaParks().size()) {
        t = ADIFPotaParks().parks()[h.index].ref;
    } else if (h.kind == ADIFMapHit::Iota && h.index < ADIFIotaGroups().size()) {
        t = ADIFIotaGroups()[h.index].ref;
    } else if (h.kind == ADIFMapHit::Park && h.index < mw.data.parks.size()) {
        t = mw.data.parks[h.index].reference;
    }
    std::vector<std::string> one = adif::watchList(t);  // as the list keeps it
    return one.size() == 1 ? one[0] : "";
}

void showWatchButton(const ADIFMapHit &h) {
    if (!mw.watchButton) return;
    std::string token = watchTokenFor(h);
    const bool satellite = h.kind == ADIFMapHit::Satellite && h.index < mw.view.satellites.size();
    if (satellite) token = mw.view.satellites[h.index].name;
    mw.watchButton.hidden = token.empty();
    mw.actions.needsLayout = YES;
    if (token.empty()) return;
    bool on = satellite ? passalerts::watching(mw.view.satellites[h.index].catalog) : onWatchList(token);
    mw.watchButton.title = on ? T(@"Watching") : T(@"Watch");
    mw.watchButton.image = [NSImage imageWithSystemSymbolName:on ? @"star.fill" : @"star" accessibilityDescription:nil];
    mw.watchButton.contentTintColor = on ? theme::markColour(@"star.fill") : nil;  // the watch list's yellow
    mw.actions.needsLayout = YES;  // its title's width too
    if (satellite) {
        mw.watchButton.toolTip = ADIFString(
            on ? trf("You are told before {what} passes over; click to stop", {{"what", token}})
               : trf("Watch {what}: a notification 10 minutes before it passes over your station, 10° up or more; and its passes under the bell",
                     {{"what", token}}));
        return;
    }
    mw.watchButton.toolTip =
        [ADIFString(on ? trf("{what} is on your watch list; click to stop watching it", {{"what", token}})
                       : trf("Watch {what}: when it is spotted, it shows in My watch list, first among the spots, and under the bell",
                             {{"what", token}})) stringByAppendingString:@"  (\u2318D)"];
}

// The editor's tokens, as the list has them.
static void fillWatchList() {
    if (!watchEditor.tokens) return;
    NSMutableArray *tokens = [NSMutableArray array];
    for (const std::string &w : watchList()) [tokens addObject:ADIFString(w)];
    watchEditor.tokens.objectValue = tokens;
}

// The list changed: saved; the spots, the panel and the editor follow it.
static void saveWatchList(const std::vector<std::string> &list) {
    settings::mapWatch.set(adif::watchListText(list));
    refreshSpots();
    ADIFMapHit h = mw.view.selectedHit;
    if (h.kind != ADIFMapHit::None) showChosenFacts(h);
    showWatchButton(h);
    fillWatchList();
}

void toggleWatch(const std::string &token) {
    if (token.empty()) return;
    std::vector<std::string> list = watchList();
    auto it = std::find(list.begin(), list.end(), token);
    if (it != list.end()) list.erase(it);
    else list.push_back(token);
    saveWatchList(list);
}

void toggleSatelliteWatch(long long catalog) {
    const satellites::Satellite *s = satelliteOf(catalog);
    if (!s) return;
    const bool on = !passalerts::watching(catalog);
    passalerts::setWatching(catalog, on, ^{
        setStatus(tr("macOS doesn't let Nextpad++ show notifications (System Settings, Notifications): the bell shows the passes"));
    });
    schedulePassAlerts();
    showWatchButton(mw.view.selectedHit);
    fillBell();
    if (!on) setStatus(trf("{what}: no longer watched.", {{"what", s->name}}));
    else if (mw.home.empty()) setStatus(tr("Its passes need your grid (Settings, Your Station)."));
    else setStatus(trf("{what}: you are told 10 minutes before it passes over.", {{"what", s->name}}));
}

void showWatchList(NSView *anchor) {
    if (!watchEditor.popover) {
        ADIFTokenCompleter *names = [[ADIFTokenCompleter alloc] init];  // the DXCC entities, by name
        NSMutableArray *entities = [NSMutableArray array];
        for (const adif::CountryInfo &c : ADIFCountries().all()) [entities addObject:ADIFString(c.name)];
        names.candidates = entities;
        if (!mw.completers) mw.completers = [NSMutableArray array];
        [mw.completers addObject:names];
        watchEditor.tokens = [[NSTokenField alloc] initWithFrame:NSMakeRect(0, 0, 340, 48)];
        watchEditor.tokens.identifier = @"map.watch.tokens";
        watchEditor.tokens.placeholderString = T(@"e.g. K1ABC, US-1234, EU-005, Bhutan");
        watchEditor.tokens.tokenizingCharacterSet = [NSCharacterSet characterSetWithCharactersInString:@",\n"];
        watchEditor.tokens.delegate = names;
        watchEditor.tokens.translatesAutoresizingMaskIntoConstraints = NO;
        [watchEditor.tokens.heightAnchor constraintGreaterThanOrEqualToConstant:48].active = YES;
        ADIFOnAction(watchEditor.tokens, ^{
            NSMutableArray *parts = [NSMutableArray array];
            for (id t in (NSArray *)watchEditor.tokens.objectValue) [parts addObject:[t description]];
            saveWatchList(adif::watchList(ADIFStd([parts componentsJoinedByString:@","])));
        });
        NSTextField *help = [NSTextField
            wrappingLabelWithString:T(@"Calls, references (a POTA park, an IOTA group…) and DXCC entities to watch for. When one is "
                                      @"spotted, it shows in My watch list (On the Air's Quick Views), first among the spots with a star, "
                                      @"and under the bell at the top. Watch in the selected panel adds what you chose.")];
        help.font = theme::small();
        help.textColor = theme::faint();
        help.translatesAutoresizingMaskIntoConstraints = NO;
        NSView *content = [[NSView alloc] initWithFrame:NSZeroRect];
        content.identifier = @"map.watch";
        [content addSubview:help];
        [content addSubview:watchEditor.tokens];
        [NSLayoutConstraint activateConstraints:@[
            [help.topAnchor constraintEqualToAnchor:content.topAnchor constant:14],
            [help.leadingAnchor constraintEqualToAnchor:content.leadingAnchor constant:14],
            [help.trailingAnchor constraintEqualToAnchor:content.trailingAnchor constant:-14],
            [help.widthAnchor constraintEqualToConstant:340],
            [watchEditor.tokens.topAnchor constraintEqualToAnchor:help.bottomAnchor constant:10],
            [watchEditor.tokens.leadingAnchor constraintEqualToAnchor:help.leadingAnchor],
            [watchEditor.tokens.trailingAnchor constraintEqualToAnchor:help.trailingAnchor],
            [watchEditor.tokens.bottomAnchor constraintEqualToAnchor:content.bottomAnchor constant:-14],
        ]];
        watchEditor.popover = ui::popover(NSPopoverBehaviorTransient, content);
    }
    fillWatchList();
    [watchEditor.popover showRelativeToRect:anchorFor(anchor).bounds ofView:anchorFor(anchor) preferredEdge:NSRectEdgeMaxY];
}

// A station's spot on a band chosen on the map and shown there; false when the map has none.
static bool selectSpot(const std::string &call, const std::string &band) {
    const std::vector<ADIFMapSpot> &spots = mw.view.spots;
    for (size_t k = 0; k < spots.size(); ++k)
        if (adif::sameStation(spots[k].spot.activator, call) && adif::equalsNoCase(spots[k].spot.band, band)) {
            ADIFMapHit h;
            h.kind = ADIFMapHit::Spot, h.index = k, h.square = adif::squareAt(spots[k].lon, spots[k].lat);
            [mw.view selectHit:h];
            centerChosen();
            return true;
        }
    return false;
}

// On the Air first; when the hunt hides the spot, the Watch List ticked, then a second look.
void chooseSpot(const std::string &call, const std::string &band) {
    if (!onAir()) switchWorkflow(1);
    if (selectSpot(call, band)) return;
    hunt::setTicks(hunt::current().ticks | adif::hunt::kWatch);
    refreshSpots();
    selectSpot(call, band);
}

void chooseStation(const std::string &call, const std::string &band) {
    if (!mw.host || !mapShown() || !onAir()) return;
    mw.choosingStation = true;
    selectSpot(call, band);
    mw.choosingStation = false;
}

#pragma mark - The bell

// A pass as bellSeen has it: whose, and about when.
static std::string passKey(const passalerts::Pass &p) { return "sat|" + std::to_string(p.catalog) + "|" + std::to_string((long long)(p.rise / 600)); }

// Tinted (theme::warning) when a watched station came since the bell was last opened, or while Spots show and the feeds have sent
// nothing for 15 minutes (900 s).
void fillBell() {
    if (!mw.bell) return;
    size_t n = mw.watchedSpots.size();
    bool unseen = false;
    for (const ADIFWatchedSpot &w : mw.watchedSpots) unseen |= !mw.bellSeen.count(w.call + "|" + w.band);
    const std::vector<passalerts::Pass> passes = passesSoon();
    for (const passalerts::Pass &p : passes) unseen |= p.rise < time(nullptr) + passalerts::kBefore && !mw.bellSeen.count(passKey(p));
    n += passes.size();
    long long now = (long long)time(nullptr);
    bool stale = mw.view.look[kLayerSpots].show && mw.newestSpot > 0 && now - mw.newestSpot >= 900;
    mw.bell.image = [NSImage imageWithSystemSymbolName:unseen ? @"bell.badge.fill" : n ? @"bell.fill" : @"bell" accessibilityDescription:nil];
    mw.bell.title = n ? ADIFString(ADIFCount(n)) : @"";
    mw.bell.imagePosition = n ? NSImageLeading : NSImageOnly;
    mw.bell.contentTintColor = unseen || stale ? theme::warning() : nil;
    std::string tip = !mw.watchedSpots.empty() ? trp("{n} station on your watch list is spotted now", "{n} stations on your watch list are spotted now", (long long)mw.watchedSpots.size())
                        : tr("None of your watch list is spotted now");
    for (const passalerts::Pass &p : passes) tip += "\n" + passalerts::titleOf(p);
    if (stale) tip += "\n" + tr("No new spots for 15 minutes or more: the feeds may have stopped");
    mw.bell.toolTip = ADIFString(tip + "\n" + tr("Click for them, and to edit the watch list"));
}

void fillBellMenu(NSMenu *menu) {
    [menu removeAllItems];
    auto heading = [&](const std::string &text) { [menu addItemWithTitle:ADIFString(text) action:nil keyEquivalent:@""].enabled = NO; };
    long long now = (long long)time(nullptr);
    bool show = mw.view.look[kLayerSpots].show;
    if (watchList().empty()) heading(tr("Your watch list is empty"));
    else if (!show) heading(tr("Spots are off: On the Air shows them"));
    else if (mw.watchedSpots.empty()) heading(tr("None of your watch list is spotted now"));
    else heading(trp("{n} watched station spotted", "{n} watched stations spotted", (long long)mw.watchedSpots.size()));
    for (const ADIFWatchedSpot &w : mw.watchedSpots) {
        std::string title = w.call;
        if (!w.khz.empty()) {
            char mhz[32];
            snprintf(mhz, sizeof mhz, "%.3f", std::atof(w.khz.c_str()) / 1000);
            title += "  " + std::string(mhz);
        }
        if (!w.mode.empty()) title += " " + w.mode;
        if (w.epoch > 0) title += "  ·  " + adif::spotAge(w.epoch, now);
        if (w.what != adif::lookupCall(w.call)) title += "  (" + w.what + ")";
        NSMenuItem *item = [menu addItemWithTitle:ADIFString(title) action:nil keyEquivalent:@""];
        item.image = [NSImage imageWithSystemSymbolName:mw.bellSeen.count(w.call + "|" + w.band) ? @"star" : @"star.fill"
                               accessibilityDescription:nil];
        std::string call = w.call, band = w.band;
        ADIFBlockMenuItem(item, ^{ chooseSpot(call, band); });
    }
    const std::vector<passalerts::Pass> passes = passesSoon();
    if (!passes.empty()) {
        [menu addItem:NSMenuItem.separatorItem];
        heading(tr("Watched satellites, the next hour"));
    }
    for (const passalerts::Pass &p : passes) {
        NSMenuItem *item = [menu addItemWithTitle:ADIFString(passalerts::titleOf(p)) action:nil keyEquivalent:@""];
        item.image = [NSImage imageWithSystemSymbolName:@"dot.radiowaves.up.forward" accessibilityDescription:nil];
        item.toolTip = ADIFString(passalerts::textOf(p));
        const long long catalog = p.catalog;
        ADIFBlockMenuItem(item, ^{ showSatellite(catalog); });
        mw.bellSeen.insert(passKey(p));
    }
    if (show && mw.newestSpot > 0 && now - mw.newestSpot >= 900) {
        [menu addItem:NSMenuItem.separatorItem];
        NSMenuItem *quiet = [menu addItemWithTitle:ADIFString(trf("No new spots for {age}: the feeds' state…",
                                                                  {{"age", adif::spotAge(mw.newestSpot, now)}}))
                                            action:nil
                                     keyEquivalent:@""];
        quiet.image = [NSImage imageWithSystemSymbolName:@"exclamationmark.triangle" accessibilityDescription:nil];
        ADIFBlockMenuItem(quiet, ^{ showSpotsPopover(); });
    }
    [menu addItem:NSMenuItem.separatorItem];
    NSMenuItem *edit = [menu addItemWithTitle:T(@"Edit Watch List…") action:nil keyEquivalent:@""];
    ADIFBlockMenuItem(edit, ^{ showWatchList(anchorFor(mw.bell)); });  // the bell, or where it shows from
    for (const ADIFWatchedSpot &w : mw.watchedSpots) mw.bellSeen.insert(w.call + "|" + w.band);  // seen now
    fillBell();
}

}  // namespace map
