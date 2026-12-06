// The Map's footer: what the map shows and what is under the pointer; and the map centred on what was chosen.
#import "Panels/Map/MapInternal.h"
#import "Panels/Map/MapView.h"
#import "Foundation/Strings.h"
#import "UI/Controls.h"

namespace map {

// ── The footer: what is under the pointer, and the workflow's state ──

void showHover(const std::string &text) {
    mw.hover.stringValue = ADIFString(text);
    mw.hover.toolTip = mw.hover.stringValue;
}

NSView *makeFooter() {
    // The status bar: what the map shows (History's QSOs and their dates; Live's stations, a dot of the feeds' health, and a
    // click for Sources and Filters), then what is under the pointer.
    mw.scopeLabel = [NSTextField labelWithString:@""];
    mw.scopeLabel.font = theme::small(NSFontWeightMedium);
    mw.scopeLabel.lineBreakMode = NSLineBreakByTruncatingTail;
    mw.scopeLabel.identifier = @"map.scope";
    ADIFOnClick(mw.scopeLabel, ^{
        if (live()) showSpotsPopover();
    });
    mw.hover = [NSTextField labelWithString:@""];
    mw.hover.font = theme::small();
    mw.hover.textColor = theme::faint();
    mw.hover.lineBreakMode = NSLineBreakByTruncatingTail;
    [mw.hover setContentCompressionResistancePriority:NSLayoutPriorityDefaultLow forOrientation:NSLayoutConstraintOrientationHorizontal];
    mw.hover.identifier = @"map.hover";
    NSStackView *footer = controlLine(@[ mw.scopeLabel, mw.hover ]);
    footer.spacing = 18;
    footer.edgeInsets = NSEdgeInsetsMake(4, 12, 5, 12);
    footer.identifier = @"map.footer";
    showHover(idleStatus());
    return footer;
}

// The map centred on what was chosen, at the zoom it has.
void centerChosen() {
    ADIFMapHit h = mw.view.selectedHit;
    double lat = 0, lon = 0;
    std::string name;
    if (h.kind == ADIFMapHit::Spot && h.index < mw.view.spots.size()) lat = mw.view.spots[h.index].lat, lon = mw.view.spots[h.index].lon;
    else if (h.kind == ADIFMapHit::Spotter && h.index < mw.view.spotters.size()) lat = mw.view.spotters[h.index].lat, lon = mw.view.spotters[h.index].lon;
    else [mw.view selectedPlace:&lat lon:&lon name:&name];
    [mw.view centerOnLon:lon lat:lat];
}

}  // namespace map
