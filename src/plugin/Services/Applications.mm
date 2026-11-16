#import "Services/Applications.h"

#import "Panels/SyncActivity/Monitor.h"
#import "Foundation/PluginHost.h"
#import "Services/Radio.h"

#include <algorithm>
#include <cstdlib>
#include <map>
#include <optional>

NSString *const ADIFApplicationsChangedNotification = @"ADIFApplicationsChanged";

namespace applications {
namespace {

std::optional<std::vector<adif::apps::Instance>> gList;
std::map<std::string, Status> gStatus;
bool gNotifyQueued = false;

// One notification for a burst of messages (WSJT-X sends a datagram a decode).
void changed() {
    if (gNotifyQueued) return;
    gNotifyQueued = true;
    dispatch_async(dispatch_get_main_queue(), ^{
        gNotifyQueued = false;
        [NSNotificationCenter.defaultCenter postNotificationName:ADIFApplicationsChangedNotification object:nil];
    });
}

// The radio New QSO follows, from the applications: rigctld switched on; else the N1MM Logger+ or MacLoggerDX with New
// QSO follows its radio ticked; else none.
void chooseRadio(const std::vector<adif::apps::Instance> &list) {
    radio::Source want = radio::kOff;
    for (const adif::apps::Instance &i : list)
        if (i.on && i.app == "rigctld") {
            if (!i.address.empty() && i.address != radio::rigctldAddress()) radio::setRigctldAddress(i.address);
            want = radio::kRigctld;
            break;
        }
    if (want == radio::kOff)
        for (const adif::apps::Instance &i : list)
            if (i.on && i.radio && (i.app == "n1mm" || i.app == "maclogger")) {
                want = i.app == "n1mm" ? radio::kN1mm : radio::kMacLogger;
                break;
            }
    if (want != radio::source()) radio::setSource(want);
}

}  // namespace

int testBase() {
    const char *base = std::getenv("ADIFLINT_TEST_PORTS");
    return base ? std::atoi(base) : 0;
}

std::string wsjtxLogPath() { return monitor::wsjtxLogPath(); }

const std::vector<adif::apps::Instance> &instances() {
    if (!gList) {
        gList = adif::apps::load([](const std::string &k) { return adifhost::setting(k); }, wsjtxLogPath());
        // Moved from Monitor's settings once: kept, so they aren't moved again.
        if (adifhost::setting("applicationsMoved") != "1")
            adif::apps::save(*gList, [](const std::string &k, const std::string &v) { adifhost::setSetting(k, v); });
    }
    return *gList;
}

const adif::apps::Instance *instance(const std::string &id) {
    for (const adif::apps::Instance &i : instances())
        if (i.id == id) return &i;
    return nullptr;
}

void setInstances(const std::vector<adif::apps::Instance> &list) {
    // An instance removed: its settings go too.
    for (const adif::apps::Instance &old : instances())
        if (std::none_of(list.begin(), list.end(), [&](const adif::apps::Instance &i) { return i.id == old.id; })) {
            std::string prefix = "application." + old.id + ".";
            adifhost::removeSettings([&](std::string_view key) { return key.substr(0, prefix.size()) == prefix; });
            gStatus.erase(old.id);
        }
    gList = list;
    adif::apps::save(list, [](const std::string &k, const std::string &v) { adifhost::setSetting(k, v); });
    chooseRadio(list);
    monitor::applicationsChanged();
    changed();
}

Status status(const std::string &id) {
    auto it = gStatus.find(id);
    Status s = it == gStatus.end() ? Status() : it->second;
    if (s.state == kHearing && CFAbsoluteTimeGetCurrent() - s.lastHeard > 60) s.state = kListening;
    return s;
}

void setStatus(const std::string &id, State state, const std::string &line) {
    Status &s = gStatus[id];
    // Listening and heard in the last minute is Hearing: worked out before comparing, so an unchanged status says nothing.
    State now = state == kListening && s.lastHeard > 0 && CFAbsoluteTimeGetCurrent() - s.lastHeard <= 60 ? kHearing : state;
    if (s.state == now && s.line == line) return;
    s.state = now;
    s.line = line;
    changed();
}

void heard(const std::string &id) {
    Status &s = gStatus[id];
    s.lastHeard = CFAbsoluteTimeGetCurrent();
    ++s.messages;
    if (s.state == kListening) s.state = kHearing;
    changed();
}

void clearStatus() {
    gStatus.clear();
    changed();
}

}  // namespace applications
