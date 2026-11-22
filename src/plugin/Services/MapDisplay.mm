// Map Display, how the Map looks: see MapDisplay.h.
#import "Services/MapDisplay.h"

#import "Foundation/L10n.h"
#import "Foundation/PluginHost.h"

NSString *const ADIFMapDisplayChangedNotification = @"ADIFMapDisplayChangedNotification";
NSString *const ADIFMapDisplayChangeKey = @"change";

namespace mapdisplay {

NSArray<NSString *> *const kPaletteTitles = @[ N(@"Standard"), N(@"Colour-blind safe"), N(@"High contrast"), N(@"Light (for printing)"), N(@"Night (red)") ];

// Spotters before "Faint grey" was a choice (mapSpotters: 0 hidden, 1 markers, 2 with calls).
int spottersFallback() {
    if (settings::mapSpotters.empty()) return 2;
    static const int kWas[] = {0, 2, 3};
    return kWas[settings::mapSpotters.get()];
}

}  // namespace mapdisplay
