// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The Map's footer, its status bar: what the map shows, what is under the pointer, the log and when its confirmations were last
// downloaded; and the map centred on what was chosen. Its parts: showHover, makeFooter, centerChosen (interface in MapInternal.h).
//
// Identifiers:  map.footer, map.scope, map.hover, map.summary, map.synced.

#import "Panels/Map/MapInternal.h"
#import "Panels/Map/MapView.h"
#import "Foundation/PluginHost.h"
#import "Foundation/Strings.h"
#import "UI/Controls.h"

namespace map {

#pragma mark - The footer

void showHover(const std::string &text) {
    mw.hover.stringValue = ADIFString(text);
    mw.hover.toolTip = mw.hover.stringValue;
}

NSView *makeFooter() {
    // The status bar: what the map shows (History's QSOs and their dates; On the Air's stations, a dot of the feeds' health, and a
    // click for Sources and Filters), then what is under the pointer; at its trailing end the log (the station, the log's name,
    // its QSOs) and when confirmations were last downloaded (a click opens Uploads & Confirmations).
    mw.scopeLabel = [NSTextField labelWithString:@""];
    mw.scopeLabel.font = theme::small(NSFontWeightMedium);
    mw.scopeLabel.lineBreakMode = NSLineBreakByTruncatingTail;
    mw.scopeLabel.identifier = @"map.scope";
    ADIFOnClick(mw.scopeLabel, ^{
        if (onAir()) showSpotsPopover();
    });
    mw.hover = [NSTextField labelWithString:@""];
    mw.hover.font = theme::small();
    mw.hover.textColor = theme::faint();
    mw.hover.lineBreakMode = NSLineBreakByTruncatingTail;
    [mw.hover setContentCompressionResistancePriority:NSLayoutPriorityDefaultLow - 1 forOrientation:NSLayoutConstraintOrientationHorizontal];
    mw.hover.identifier = @"map.hover";
    mw.summaryLabel = [NSTextField labelWithString:@""];
    mw.summaryLabel.font = theme::small();
    mw.summaryLabel.textColor = theme::faint();
    mw.summaryLabel.lineBreakMode = NSLineBreakByTruncatingMiddle;
    [mw.summaryLabel setContentCompressionResistancePriority:NSLayoutPriorityDefaultLow forOrientation:NSLayoutConstraintOrientationHorizontal];
    mw.summaryLabel.identifier = @"map.summary";
    mw.synced = [NSButton buttonWithTitle:@"" target:nil action:nil];
    mw.synced.bordered = NO;
    mw.synced.font = theme::small();
    mw.synced.contentTintColor = theme::faint();
    mw.synced.image = [NSImage imageWithSystemSymbolName:@"arrow.triangle.2.circlepath" accessibilityDescription:nil];
    mw.synced.imagePosition = NSImageLeading;
    mw.synced.identifier = @"map.synced";
    ADIFOnAction(mw.synced, ^{ adifhost::openUploads(); });
    [mw.synced setContentCompressionResistancePriority:NSLayoutPriorityDefaultLow + 1 forOrientation:NSLayoutConstraintOrientationHorizontal];
    NSStackView *footer = [[NSStackView alloc] initWithFrame:NSZeroRect];
    for (NSView *v in @[ mw.scopeLabel, mw.hover ]) [footer addView:v inGravity:NSStackViewGravityLeading];
    for (NSView *v in @[ mw.summaryLabel, mw.synced ]) [footer addView:v inGravity:NSStackViewGravityTrailing];
    footer.spacing = 18;
    footer.edgeInsets = NSEdgeInsetsMake(4, 12, 5, 12);
    footer.identifier = @"map.footer";
    showHover(idleStatus());
    fillSynced();
    return footer;
}

#pragma mark - The map centred on the choice

void centerChosen() {
    ADIFMapHit h = mw.view.selectedHit;
    double lat = 0, lon = 0;
    std::string name;
    if (h.kind == ADIFMapHit::Spot && h.index < mw.view.spots.size()) lat = mw.view.spots[h.index].lat, lon = mw.view.spots[h.index].lon;
    else if (h.kind == ADIFMapHit::Spotter && h.index < mw.view.spotters.size())
        lat = mw.view.spotters[h.index].lat, lon = mw.view.spotters[h.index].lon;
    else [mw.view selectedPlace:&lat lon:&lon name:&name];
    [mw.view centerOnLon:lon lat:lat];
}

}  // namespace map
