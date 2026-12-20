// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// Map Display, how the Map looks: see MapDisplay.h. Its parts: the notification's name, the palettes' titles and the Spotters
// choice of earlier versions.
#import "Services/MapDisplay.h"

#import "Foundation/L10n.h"
#import "Foundation/PluginHost.h"

NSString *const ADIFMapLookShownNotification = @"ADIFMapLookShown";

namespace mapdisplay {

NSArray<NSString *> *const kPaletteTitles =
    @[ N(@"Standard"), N(@"Colour-blind safe"), N(@"High contrast"), N(@"Light (for printing)"), N(@"Night (red)") ];

// mapSpotters as versions before "Faint grey" kept it (0 hidden, 1 markers, 2 with calls), each in mapSpotterStyle's numbers (0
// hidden, 2 markers, 3 with calls).
int spottersFallback() {
    if (settings::mapSpotters.empty()) return 2;
    static const int kWas[] = {0, 2, 3};
    return kWas[settings::mapSpotters.get()];
}

}  // namespace mapdisplay
