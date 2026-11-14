// The watch list: the calls, references and DXCC entities you want to know are on the air; the header's bell.
#import "Panels/Map/MapInternal.h"
#import "L10n.h"
#import "MapView.h"
#import "Country.h"
#import "IotaGroups.h"
#import "PotaParks.h"
#import "PluginHost.h"
#import "ToolWindow.h"
#include "adif_enrich.h"
#include "adif_world.h"

#include <algorithm>
#include <set>

using namespace adifhost;

namespace worldmap {

// ── The watch list: the calls, references and DXCC entities you want to know are on the air ──

std::vector<std::string> watchList() { return adif::watchList(setting("mapWatch")); }

bool onWatchList(const std::string &token) {
    std::vector<std::string> list = watchList();
    return !token.empty() && std::find(list.begin(), list.end(), token) != list.end();
}

// What Watch watches for what is chosen: a spotted station's or a contact's call, a park's or an
// IOTA group's reference, a DXCC entity; "" for anything else (a place with several stations).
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

// The selected panel's Watch: whether what is chosen is on the list.
void showWatchButton(const ADIFMapHit &h) {
    if (!mw.watchButton) return;
    std::string token = watchTokenFor(h);
    mw.watchButton.hidden = token.empty();
    mw.actions.needsLayout = YES;
    if (token.empty()) return;
    bool on = onWatchList(token);
    mw.watchButton.title = on ? T(@"Watching") : T(@"Watch");
    mw.watchButton.image = [NSImage imageWithSystemSymbolName:on ? @"star.fill" : @"star" accessibilityDescription:nil];
    mw.watchButton.contentTintColor = on ? theme::markColour(@"star.fill") : nil;  // the watch list's yellow
    mw.actions.needsLayout = YES;  // its title's width too
    mw.watchButton.toolTip = [ADIFString(on ? trf("{what} is on your watch list; click to stop watching it", {{"what", token}})
                                            : trf("Watch {what}: when it is spotted, it shows in My watch list, first among the spots, and under the bell",
                                                  {{"what", token}})) stringByAppendingString:@"  (\u2318D)"];
}

// The editor's tokens, as the list has them.
void fillWatchList() {
    if (!mw.watchTokens) return;
    NSMutableArray *tokens = [NSMutableArray array];
    for (const std::string &w : watchList()) [tokens addObject:ADIFString(w)];
    mw.watchTokens.objectValue = tokens;
}

// The list changed: saved; the spots, the panel and the editor follow it.
void saveWatchList(const std::vector<std::string> &list) {
    setSetting("mapWatch", adif::watchListText(list));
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

// The watch list's editor, beside `anchor` (Watch List... in Spots, or the bell).
void showWatchList(NSView *anchor) {
    if (!mw.watchPopover) {
        ADIFTokenCompleter *names = [[ADIFTokenCompleter alloc] init];  // the DXCC entities, by name
        NSMutableArray *entities = [NSMutableArray array];
        for (const adif::CountryInfo &c : ADIFCountries().all()) [entities addObject:ADIFString(c.name)];
        names.candidates = entities;
        if (!mw.completers) mw.completers = [NSMutableArray array];
        [mw.completers addObject:names];
        mw.watchTokens = [[NSTokenField alloc] initWithFrame:NSMakeRect(0, 0, 340, 48)];
        mw.watchTokens.identifier = @"map.watch.tokens";
        mw.watchTokens.placeholderString = T(@"e.g. K1ABC, US-1234, EU-005, Bhutan");
        mw.watchTokens.tokenizingCharacterSet = [NSCharacterSet characterSetWithCharactersInString:@",\n"];
        mw.watchTokens.delegate = names;
        mw.watchTokens.translatesAutoresizingMaskIntoConstraints = NO;
        [mw.watchTokens.heightAnchor constraintGreaterThanOrEqualToConstant:48].active = YES;
        ADIFOnAction(mw.watchTokens, ^{
            NSMutableArray *parts = [NSMutableArray array];
            for (id t in (NSArray *)mw.watchTokens.objectValue) [parts addObject:[t description]];
            saveWatchList(adif::watchList(ADIFStd([parts componentsJoinedByString:@","])));
        });
        NSTextField *help = [NSTextField
            wrappingLabelWithString:T(@"Calls, references (a POTA park, an IOTA group...) and DXCC entities to watch for. When one is spotted, it "
                                      @"shows in My watch list (Live's Quick Views), first among the spots with a star, and under the bell at "
                                      @"the top. Watch in the selected panel adds what you chose.")];
        help.font = theme::small();
        help.textColor = theme::faint();
        help.translatesAutoresizingMaskIntoConstraints = NO;
        NSView *content = [[NSView alloc] initWithFrame:NSZeroRect];
        content.identifier = @"map.watch";
        [content addSubview:help];
        [content addSubview:mw.watchTokens];
        [NSLayoutConstraint activateConstraints:@[
            [help.topAnchor constraintEqualToAnchor:content.topAnchor constant:14],
            [help.leadingAnchor constraintEqualToAnchor:content.leadingAnchor constant:14],
            [help.trailingAnchor constraintEqualToAnchor:content.trailingAnchor constant:-14],
            [help.widthAnchor constraintEqualToConstant:340],
            [mw.watchTokens.topAnchor constraintEqualToAnchor:help.bottomAnchor constant:10],
            [mw.watchTokens.leadingAnchor constraintEqualToAnchor:help.leadingAnchor],
            [mw.watchTokens.trailingAnchor constraintEqualToAnchor:help.trailingAnchor],
            [mw.watchTokens.bottomAnchor constraintEqualToAnchor:content.bottomAnchor constant:-14],
        ]];
        NSViewController *vc = [[NSViewController alloc] init];
        vc.view = content;
        mw.watchPopover = [[NSPopover alloc] init];
        mw.watchPopover.contentViewController = vc;
        theme::hostPopover(mw.watchPopover);
        mw.watchPopover.behavior = NSPopoverBehaviorTransient;
    }
    fillWatchList();
    [mw.watchPopover showRelativeToRect:anchor.bounds ofView:anchor preferredEdge:NSRectEdgeMaxY];
}

// A spotted station chosen on the map, in Live (My watch list, when the Quick View hides it).
void chooseSpot(const std::string &call, const std::string &band) {
    if (!live()) switchWorkflow(1);
    for (int pass = 0; pass < 2; ++pass) {
        const std::vector<ADIFMapSpot> &spots = mw.view.spots;
        for (size_t k = 0; k < spots.size(); ++k)
            if (spots[k].spot.activator == call && spots[k].spot.band == band) {
                ADIFMapHit h;
                h.kind = ADIFMapHit::Spot, h.index = k, h.square = adif::squareAt(spots[k].lon, spots[k].lat);
                [mw.view selectHit:h];
                centerChosen();
                return;
            }
        if (pass == 0) chooseQuickView(kWatchView);
    }
}

// The header's bell: how many stations on your watch list are spotted; orange when one came since
// it was last opened, or when the feeds have sent nothing for 15 minutes.
void fillBell() {
    if (!mw.bell) return;
    size_t n = mw.watchedSpots.size();
    bool unseen = false;
    for (const ADIFWatchedSpot &w : mw.watchedSpots) unseen |= !mw.bellSeen.count(w.call + "|" + w.band);
    long long now = (long long)time(nullptr);
    bool stale = mw.view.style[kLayerSpots].show && mw.newestSpot > 0 && now - mw.newestSpot >= 900;
    mw.bell.image = [NSImage imageWithSystemSymbolName:unseen ? @"bell.badge.fill" : n ? @"bell.fill" : @"bell" accessibilityDescription:nil];
    mw.bell.title = n ? ADIFString(grouped(n)) : @"";
    mw.bell.imagePosition = n ? NSImageLeading : NSImageOnly;
    mw.bell.contentTintColor = unseen || stale ? theme::warning() : nil;
    std::string tip = n ? trp("{n} station on your watch list is spotted now", "{n} stations on your watch list are spotted now", (long long)n)
                        : tr("None of your watch list is spotted now");
    if (stale) tip += "\n" + tr("No new spots for 15 minutes or more: the feeds may have stopped");
    mw.bell.toolTip = ADIFString(tip + "\n" + tr("Click for them, and to edit the watch list"));
}

// The bell's menu: the watched stations spotted (each chooses its spot, in Live), whether the
// feeds have gone quiet, and the watch list's editor.
void fillBellMenu(NSMenu *menu) {
    [menu removeAllItems];
    auto heading = [&](const std::string &text) { [menu addItemWithTitle:ADIFString(text) action:nil keyEquivalent:@""].enabled = NO; };
    long long now = (long long)time(nullptr);
    bool show = mw.view.style[kLayerSpots].show;
    if (watchList().empty()) heading(tr("Your watch list is empty"));
    else if (!show) heading(tr("Spots are off: Live shows them"));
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
        item.image = [NSImage imageWithSystemSymbolName:mw.bellSeen.count(w.call + "|" + w.band) ? @"star" : @"star.fill" accessibilityDescription:nil];
        std::string call = w.call, band = w.band;
        ADIFBlockMenuItem(item, ^{ chooseSpot(call, band); });
    }
    if (show && mw.newestSpot > 0 && now - mw.newestSpot >= 900) {
        [menu addItem:NSMenuItem.separatorItem];
        NSMenuItem *quiet = [menu addItemWithTitle:ADIFString(trf("No new spots for {age}: the feeds' state...", {{"age", adif::spotAge(mw.newestSpot, now)}}))
                                            action:nil
                                     keyEquivalent:@""];
        quiet.image = [NSImage imageWithSystemSymbolName:@"exclamationmark.triangle" accessibilityDescription:nil];
        ADIFBlockMenuItem(quiet, ^{ showSpotsPopover(); });
    }
    [menu addItem:NSMenuItem.separatorItem];
    NSMenuItem *edit = [menu addItemWithTitle:T(@"Edit Watch List...") action:nil keyEquivalent:@""];
    ADIFBlockMenuItem(edit, ^{ showWatchList(mw.bell); });
    for (const ADIFWatchedSpot &w : mw.watchedSpots) mw.bellSeen.insert(w.call + "|" + w.band);  // seen now
    fillBell();
}

}  // namespace worldmap
