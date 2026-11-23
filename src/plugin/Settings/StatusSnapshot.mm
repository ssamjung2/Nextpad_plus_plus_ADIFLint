// SPDX-License-Identifier: GPL-3.0-or-later

// Settings' status snapshot: see StatusSnapshot.h. Its parts: making one on the queue, keeping the last, and reading it.
#import "Settings/StatusSnapshot.h"

#import "Foundation/MainThread.h"
#import "Foundation/Signposts.h"
#import "Foundation/Strings.h"
#import "Services/Lookup.h"
#import "Services/Tqsl.h"

#include <memory>

namespace settingsstatus {

namespace {

std::shared_ptr<Snapshot> gLast;  // the session's last
void (^gArrived)(void);
bool gMaking = false, gAgain = false;
uint64_t gRemembered = 0;  // a change Settings made itself: a snapshot begun before it is out of date

dispatch_queue_t queue() {
    static dispatch_queue_t q = dispatch_queue_create("org.nextpad.adiflint.settings.status", DISPATCH_QUEUE_SERIAL);
    return q;
}

// On the queue: TQSL's certificates read once, each one's key tested with its callsign's saved passphrase, and its Station
// Locations.
Certificates readCertificates(bool installed) {
    Certificates out;
    out.installed = installed;
    out.list = tqslcert::certificates();
    for (const adif::TqslCertificate &c : out.list) {
        out.states.push_back(tqslcert::state(c));
        out.passphrases.push_back(ADIFTqslPassphrase(ADIFString(c.call)) != nil);
    }
    out.locations = tqsl::locationNames();
    return out;
}

void make() {
    gMaking = true;
    uint64_t began = gRemembered;
    // On the main thread, what to ask: the accounts listed (the accounts file, already in memory), and whether TQSL's application is
    // there (the tqslPath setting, which only the main thread reads, or its usual places).
    std::vector<std::pair<const integrations::Integration *, std::string>> accounts = integrations::credentialsToRead();
    bool installed = tqslcert::tqslInstalled();
    dispatch_async(queue(), ^{
        auto made = std::make_shared<Snapshot>();
        {
            SIGNPOST_INTERVAL(signposts::settings(), "statusSnapshot");
            made->credentials = integrations::readCredentials(accounts);
            made->certificates = readCertificates(installed);
            made->certificatesRead = true;
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            gMaking = false;
            bool outOfDate = began != gRemembered;
            if (!outOfDate) {
                gLast = made;
                if (gArrived) gArrived();
            }
            if (gAgain || outOfDate) {
                gAgain = false;
                make();
            }
        });
    });
}

const integrations::Credentials &known() {
    static const integrations::Credentials none;
    return gLast ? gLast->credentials : none;
}

}  // namespace

const Snapshot *last() {
    ADIF_ASSERT_MAIN("Settings' status snapshot read (settingsstatus::last)");
    return gLast.get();
}

void request() {
    ADIF_ASSERT_MAIN("Settings' status snapshot asked for (settingsstatus::request)");
    if (gMaking) gAgain = true;
    else make();
}

void remember(const integrations::Integration &in, NSString *label, bool saved, NSString *user) {
    auto now = gLast ? std::make_shared<Snapshot>(*gLast) : std::make_shared<Snapshot>();
    now->credentials.keep(in, ADIFStd(label ?: @""), {saved, saved ? user : nil});
    gLast = now;
    ++gRemembered;
    request();
}

void setArrived(void (^arrived)(void)) { gArrived = arrived; }

void forget() {
    gLast = nullptr;
    ++gRemembered;  // one being made is out of date: dropped, and made again
}

std::vector<integrations::Account> listed(integrations::Scope scope) { return integrations::listed(scope, known()); }
bool usable(const integrations::Account &a) { return integrations::usable(a, known()); }
const integrations::Account *lookupAccount() { return integrations::lookupAccount(known()); }
NSString *unmet(const integrations::Account &a, integrations::Capability c) { return integrations::unmet(a, c, known()); }

const integrations::Saved *credential(const integrations::Integration &in, NSString *label) {
    return gLast ? gLast->credentials.find(in, ADIFStd(label ?: @"")) : nullptr;
}

NSString *accountUser(const char *integration) {
    const integrations::Integration *in = integrations::find(integration);
    if (!in) return nil;
    for (const integrations::Account &a : integrations::config().accounts) {
        if (a.integration != integration || !usable(a)) continue;
        const integrations::Saved *s = credential(*in, ADIFString(a.label));
        return s ? s->user : @"";  // not known yet: counted as saved, as usable counts it
    }
    return nil;
}

const Certificates *certificates() { return gLast && gLast->certificatesRead ? &gLast->certificates : nullptr; }

}  // namespace settingsstatus
