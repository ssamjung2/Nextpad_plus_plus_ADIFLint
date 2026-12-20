// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// Settings → Applications as the plugin keeps it: see Applications.h. Its parts: the one notification for a burst, the
// radio chosen, the list read and kept, and each one's status (Hearing for a minute after its last message).
#import "Services/Applications.h"

#import "Services/Capture.h"
#import "Foundation/L10n.h"
#import "Foundation/MainThread.h"
#import "Foundation/PluginHost.h"
#import "Foundation/Timers.h"
#import "Services/Radio.h"

#include <algorithm>
#include <cfloat>
#include <cstdlib>
#include <map>
#include <optional>

NSString *const ADIFApplicationsChangedNotification = @"ADIFApplicationsChanged";

namespace applications {
namespace {

std::optional<std::vector<adif::apps::Instance>> gList;
std::map<std::string, Status> gStatus;
bool gNotifyQueued = false;
NSTimer *gQuiet = nil;  // set for when the next Hearing becomes Listening (a minute after its last message)
constexpr double kHearingFor = 60;

// One notification for a burst of messages (WSJT-X sends a datagram a decode).
void changed() {
    ADIF_ASSERT_MAIN("the applications' change (applications' changed)");  // its flag is unlocked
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

std::string wsjtxLogPath() { return capture::wsjtxLogPath(); }

namespace {

// Where adif_applications keeps the instances: each one's keys, their list, and applicationsMoved (the settings of 1.10 and
// earlier taken in).
std::function<void(const std::string &, const std::string &)> keepInstances() {
    return settings::writerOf({&settings::applications.spec, &settings::applicationsMoved.spec, &settings::application.spec});
}

}  // namespace

const std::vector<adif::apps::Instance> &instances() {
    if (!gList) {
        // While no list has been kept, the list is made from Sync Activity's settings of 1.10 and earlier (when it was
        // Monitor), its sources, ports and watched files, and from the radio's source.
        gList = adif::apps::load(settings::readerOf({&settings::applications.spec, &settings::applicationsMoved.spec, &settings::application.spec,
                                                     &settings::monitorTarget.spec, &settings::monitorWsjtx.spec, &settings::monitorWsjtxPort.spec,
                                                     &settings::monitorAdif.spec, &settings::monitorAdifPort.spec, &settings::monitorN1mm.spec,
                                                     &settings::monitorN1mmPort.spec, &settings::monitorTcp.spec, &settings::monitorTcpPort.spec,
                                                     &settings::monitorMaclogger.spec, &settings::monitorMacloggerPort.spec,
                                                     &settings::monitorFiles.spec, &settings::monitorMulticast.spec, &settings::monitorAutoStart.spec,
                                                     &settings::radioSource.spec, &settings::radioRigctld.spec}),
                                 wsjtxLogPath());
        // Kept at once (applicationsMoved with them), so the settings of 1.10 and earlier are read only this once.
        if (!settings::applicationsMoved.get()) adif::apps::save(*gList, keepInstances());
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
            settings::removeUnder(settings::application.spec, old.id);
            gStatus.erase(old.id);
        }
    gList = list;
    adif::apps::save(list, keepInstances());
    chooseRadio(list);
    capture::applicationsChanged();
    changed();
}

Status status(const std::string &id) {
    auto it = gStatus.find(id);
    Status s = it == gStatus.end() ? Status() : it->second;
    if (s.state == kHearing && CFAbsoluteTimeGetCurrent() - s.lastHeard > 60) s.state = kListening;
    return s;
}

NSString *stateWord(const adif::apps::Instance &i) {
    switch (i.on ? status(i.id).state : kOff) {
        case kOff: return T(@"Off");
        case kStopped: return T(@"Ready");
        case kListening: return T(@"Listening");
        case kHearing: return T(@"Hearing");
        case kProblem: return T(@"Needs attention");
    }
    return T(@"Off");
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

namespace {

// A minute after an application's last message, its Hearing becomes Listening, and the others are told then: heard() tells them only
// when its state changes, not at each message (WSJT-X sends one a decode).
void tellWhenQuiet() {
    if (gQuiet) return;
    double now = CFAbsoluteTimeGetCurrent(), soonest = DBL_MAX;
    for (const auto &[id, s] : gStatus)
        if (s.state == kHearing && s.lastHeard > 0) soonest = std::min(soonest, s.lastHeard + kHearingFor - now);
    if (soonest == DBL_MAX) return;
    gQuiet = ui::after(std::max(0.5, soonest + 0.1), nil, ^(NSTimer *) {
        gQuiet = nil;
        double at = CFAbsoluteTimeGetCurrent();
        bool quiet = false;
        for (auto &[id, s] : gStatus)
            if (s.state == kHearing && at - s.lastHeard > kHearingFor) s.state = kListening, quiet = true;
        if (quiet) changed();
        tellWhenQuiet();
    });
}

}  // namespace

void heard(const std::string &id) {
    Status &s = gStatus[id];
    s.lastHeard = CFAbsoluteTimeGetCurrent();
    ++s.messages;
    if (s.state == kListening) {  // Listening becomes Hearing: said; another message from it changes no state, so says nothing
        s.state = kHearing;
        changed();
    }
    tellWhenQuiet();
}

void clearStatus() {
    gStatus.clear();
    changed();
}

}  // namespace applications
