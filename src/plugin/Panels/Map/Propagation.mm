// The Map's propagation: space weather (NOAA SWPC) in the header and its popover, and the beacons' timer.
#import "Panels/Map/MapInternal.h"
#import "L10n.h"
#import "MapView.h"
#import "Network.h"
#import "Solar.h"
#import "ToolWindow.h"

#include <algorithm>
#include <cmath>
#include <tuple>

namespace worldmap {

// ── Propagation: space weather (NOAA SWPC) and the NCDXF beacons ──

// "SFI 101 · K 2- · A 11", or "" before any.
std::string solarSummary() {
    const adif::SpaceWeather &w = solar::weather();
    std::string out;
    auto add = [&](const std::string &part) { out += (out.empty() ? "" : "  \u00B7  ") + part; };
    if (w.sfi > 0) add("SFI " + std::to_string(std::lround(w.sfi)));
    if (w.kp >= 0) add("K " + adif::kpText(w.kp));
    if (w.ap >= 0) add("A " + std::to_string(w.ap));
    return out;
}

void showSituation();
void fillBandConditions();

// The header's space weather: the indices, coloured by the NOAA geomagnetic storm scale; or the
// offer to turn it on.
void fillSolarTile() {
    if (!mw.solarTile) return;
    bool on = flag("mapSolar", false);
    std::string sum = solarSummary();
    const adif::SpaceWeather &w = solar::weather();
    mw.solarTile.title = on && !sum.empty() ? ADIFString(sum) : T(@"Space weather");
    mw.solarTile.contentTintColor = !on || sum.empty() ? theme::faint()
                                    : w.g >= 3 ? theme::error()
                                    : w.g >= 1 ? theme::warning()
                                               : NSColor.labelColor;
    mw.solarTile.toolTip = ADIFString(on ? solar::status() + (w.g >= 0 ? "; " + trf("geomagnetic storms G{g} ({text})", {{"g", std::to_string(w.g)}, {"text", w.gText}}) : "") +
                                               ". " + tr("Click for more")
                                         : tr("Solar flux, the K and A indices, X-rays and the NOAA scales from NOAA SWPC: click to turn on"));
}

// "▁▂▃" for the last day's Kp, a bar each 3 hours.
std::string kpBars(const adif::SpaceWeather &w) {
    static const char *const kBars[] = {"\u2581", "\u2582", "\u2583", "\u2584", "\u2585", "\u2586", "\u2587", "\u2588"};
    std::string out;
    for (const auto &[at, kp] : w.kpRecent) out += kBars[std::clamp((int)std::lround(kp * 7 / 9), 0, 7)];
    return out;
}

void showSolarPopover();

// The popover's content, again as the data changes.
NSView *solarPopoverView() {
    const adif::SpaceWeather &w = solar::weather();
    bool on = flag("mapSolar", false);
    NSMutableArray<NSView *> *parts = [NSMutableArray array];
    NSTextField *title = [NSTextField labelWithString:T(@"Space weather")];
    title.font = [NSFont boldSystemFontOfSize:NSFont.systemFontSize];
    [parts addObject:title];
    NSButton *box = ADIFCheckbox(@"Get space weather from NOAA SWPC", on);
    box.toolTip = T(@"Every 15 minutes while the Map is open, from services.swpc.noaa.gov; nothing in Offline mode");
    box.identifier = @"map.solar.on";
    [box setContentCompressionResistancePriority:NSLayoutPriorityRequired forOrientation:NSLayoutConstraintOrientationHorizontal];
    __weak NSButton *weakBox = box;
    ADIFOnAction(box, ^{
        saveFlag("mapSolar", weakBox.state == NSControlStateValueOn);
        updatePropagation();
        fillSolarTile();
        showSolarPopover();
    });
    [parts addObject:box];
    if (on) {
        auto day = [](const std::string &iso) {  // "2026-10-23T20:00:00" as "Oct 23, 20:00 UTC"
            if (iso.size() < 16) return iso;
            struct tm tm{};
            tm.tm_year = std::atoi(iso.substr(0, 4).c_str()) - 1900, tm.tm_mon = std::atoi(iso.substr(5, 2).c_str()) - 1, tm.tm_mday = std::atoi(iso.substr(8, 2).c_str());
            tm.tm_hour = std::atoi(iso.substr(11, 2).c_str()), tm.tm_min = std::atoi(iso.substr(14, 2).c_str());
            return utcAt((long long)timegm(&tm), "%Y-%m-%d %H:%M UTC");
        };
        std::vector<std::pair<std::string, std::string>> rows;
        rows.push_back({tr("Solar flux (10.7 cm)"), w.sfi > 0 ? std::to_string(std::lround(w.sfi)) + " sfu  (" + day(w.sfiTime) + ")" : ""});
        rows.push_back({tr("Planetary K"), w.kp >= 0 ? adif::kpText(w.kp) + "  (" + day(w.kpTime) + ")" : ""});
        if (!w.kpRecent.empty()) rows.push_back({tr("K, the last 24 hours"), kpBars(w)});
        rows.push_back({tr("A index"), w.ap >= 0 ? std::to_string(w.ap) + "  (" + w.apDate + ")" : ""});
        rows.push_back({tr("X-rays"), w.xray > 0 ? adif::flareClass(w.xray) + "  (" + day(w.xrayTime) + ")" : ""});
        auto scale = [](const char *letter, int n, const std::string &text) { return n < 0 ? std::string() : letter + std::to_string(n) + " " + text; };
        std::string scales = scale("R", w.r, w.rText);
        for (const std::string &x : {scale("S", w.s, w.sText), scale("G", w.g, w.gText)})
            if (!x.empty()) scales += (scales.empty() ? "" : "  \u00B7  ") + x;
        rows.push_back({tr("NOAA scales"), scales});
        NSGridView *grid = [NSGridView gridViewWithNumberOfColumns:2 rows:0];
        grid.rowSpacing = 4;
        grid.columnSpacing = 10;
        grid.identifier = @"map.solar.facts";
        for (const auto &[label, value] : rows) {
            NSTextField *l = [NSTextField labelWithString:ADIFString(label)], *v = [NSTextField labelWithString:ADIFString(value.empty() ? tr("Unavailable") : value)];
            l.textColor = theme::faint();
            v.font = theme::digits(NSFont.systemFontSize, NSFontWeightRegular);
            [grid addRowWithViews:@[ l, v ]];
        }
        [grid columnAtIndex:0].xPlacement = NSGridCellPlacementTrailing;
        [parts addObject:grid];
        NSTextField *status = [NSTextField wrappingLabelWithString:ADIFString(solar::status())];
        status.font = theme::small();
        status.textColor = theme::faint();
        status.identifier = @"map.solar.status";
        [status.widthAnchor constraintLessThanOrEqualToConstant:340].active = YES;
        [parts addObject:status];
        NSButton *refreshButton = [NSButton buttonWithTitle:T(@"Refresh") target:nil action:nil];
        ADIFOnAction(refreshButton, ^{
            setStatus(solar::refreshNow());
            showSolarPopover();
        });
        NSButton *source = [NSButton buttonWithTitle:T(@"NOAA SWPC (public domain)") target:nil action:nil];
        source.bordered = NO;
        source.contentTintColor = NSColor.linkColor;
        source.toolTip = T(@"The Space Weather Prediction Center's site, in your browser");
        ADIFOnAction(source, ^{ ADIFOpenURL(@"https://www.swpc.noaa.gov/"); });
        NSStackView *buttons = [NSStackView stackViewWithViews:@[ refreshButton, source ]];
        [parts addObject:buttons];
    }
    NSStackView *stack = [NSStackView stackViewWithViews:parts];
    stack.orientation = NSUserInterfaceLayoutOrientationVertical;
    stack.alignment = NSLayoutAttributeLeading;
    stack.spacing = 8;
    stack.edgeInsets = NSEdgeInsetsMake(12, 14, 12, 14);
    return stack;
}

void showSolarPopover() {
    if (!mw.solarTile) return;
    if (!mw.solarPopover) {
        mw.solarPopover = [[NSPopover alloc] init];
        mw.solarPopover.behavior = NSPopoverBehaviorTransient;
        mw.solarPopover.contentViewController = [[NSViewController alloc] init];
    }
    NSView *content = solarPopoverView();
    mw.solarPopover.contentViewController.view = content;
    theme::hostPopover(mw.solarPopover);
    [content layoutSubtreeIfNeeded];
    NSSize fit = content.fittingSize;
    mw.solarPopover.contentSize = NSMakeSize(std::max<CGFloat>(fit.width, 320) + 16, fit.height);  // room for the checkbox's whole title
    if (!mw.solarPopover.shown) [mw.solarPopover showRelativeToRect:mw.solarTile.bounds ofView:mw.solarTile preferredEdge:NSRectEdgeMaxY];
}

// What propagation wants while the Map is open: space weather (the tile's switch, the Aurora layer)
// and the beacons' timer, which redraws them as they take turns.
void updatePropagation() {
    bool open = mw.window && mw.window.visible;
    solar::setWanted(open && flag("mapSolar", false), open && flag("mapAurora", false));
    if (open && flag("mapBeacons", false)) {
        if (!mw.beaconTimer)
            mw.beaconTimer = [NSTimer scheduledTimerWithTimeInterval:1
                                                             repeats:YES
                                                               block:^(NSTimer *) {
                                                                   static long long slot = -1;
                                                                   long long now = (long long)std::floor([[NSDate date] timeIntervalSince1970] / 10);
                                                                   if (now == slot) return;
                                                                   slot = now;
                                                                   mw.view.needsDisplay = YES;
                                                                   if (mw.view.selectedHit.kind == ADIFMapHit::Beacon) showChosenFacts(mw.view.selectedHit);
                                                               }];
    } else {
        [mw.beaconTimer invalidate];
        mw.beaconTimer = nil;
    }
}

}  // namespace worldmap
