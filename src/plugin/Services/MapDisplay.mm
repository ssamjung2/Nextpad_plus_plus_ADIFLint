// Map Display, how the Map looks: see MapDisplay.h.
#import "Services/MapDisplay.h"

#import "Foundation/L10n.h"
#import "Foundation/PluginHost.h"

#include <algorithm>
#include <cstdlib>

using namespace adifhost;

NSString *const ADIFMapDisplayChangedNotification = @"ADIFMapDisplayChangedNotification";
NSString *const ADIFMapDisplayChangeKey = @"change";

namespace mapdisplay {

NSArray<NSString *> *const kPaletteTitles = @[ N(@"Standard"), N(@"Colour-blind safe"), N(@"High contrast"), N(@"Light (for printing)"), N(@"Night (red)") ];

bool flag(const char *key, bool fallback) {
    std::string v = setting(key);
    return v.empty() ? fallback : v == "1";
}
int number(const char *key, int fallback, int max) {
    std::string v = setting(key);
    int n = v.empty() ? fallback : std::atoi(v.c_str());
    return std::clamp(n, 0, max);
}
void saveFlag(const char *key, bool on) { setSetting(key, on ? "1" : "0"); }

std::vector<std::string> splitSetting(const char *key, char sep) {
    std::string v = setting(key);
    std::vector<std::string> out;
    for (size_t b = 0; b <= v.size();) {
        size_t e = v.find(sep, b);
        if (e == std::string::npos) e = v.size();
        std::string item = v.substr(b, e - b);
        while (!item.empty() && item.front() == ' ') item.erase(item.begin());
        while (!item.empty() && item.back() == ' ') item.pop_back();
        if (!item.empty()) out.push_back(item);
        b = e + 1;
    }
    return out;
}

// Spotters before "Faint grey" was a choice (mapSpotters: 0 hidden, 1 markers, 2 with calls).
int spotterStyleFallback() {
    std::string old = setting("mapSpotters");
    if (old.empty()) return 2;
    static const int kWas[] = {0, 2, 3};
    return kWas[std::clamp(std::atoi(old.c_str()), 0, 2)];
}

}  // namespace mapdisplay
