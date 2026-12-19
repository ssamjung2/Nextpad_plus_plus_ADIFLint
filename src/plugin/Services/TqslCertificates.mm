// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// TQSL's callsign certificates on this Mac: see TqslCertificates.h. Its parts: a key's test, the certificates read from TQSL's
// folder, titled and described, each one's state with the passphrase saved for it, and TQSL found and opened.
#import "Services/TqslCertificates.h"
#import "Services/TqslCertificatesInternal.h"

#import <Cocoa/Cocoa.h>

#import "Foundation/L10n.h"
#import "Services/Lookup.h"
#import "Foundation/PluginHost.h"
#import "Foundation/Strings.h"
#import "Services/Tqsl.h"
#import "Foundation/Signposts.h"

#include "adif_spec.h"

#include <algorithm>
#include <vector>

using namespace adifhost;

namespace tqslcert {
namespace {

// The key file's text for a certificate's callsign (keys/ in TQSL's folder), or "".
std::string keyFile(const adif::TqslCertificate &c) {
    std::string folder = tqsl::folder();
    if (folder.empty()) return {};
    NSData *keys = [NSData dataWithContentsOfFile:ADIFString(folder + "/keys/" + adif::tqslKeyFileName(c.call))];
    return keys ? std::string((const char *)keys.bytes, keys.length) : std::string();
}

}  // namespace

adif::TqslKeyCheck check(const adif::TqslCertificate &c, NSString *passphrase) {
    return adif::checkTqslPassphrase(keyFile(c), c.publicKey, (passphrase ?: @"").UTF8String);
}

std::vector<adif::TqslCertificate> certificates() {
    SIGNPOST_INTERVAL(signposts::settings(), "certificates");
    std::vector<adif::TqslCertificate> certs;
    std::string folder = tqsl::folder();
    if (!folder.empty())
        if (NSData *data = [NSData dataWithContentsOfFile:ADIFString(folder + "/certs/user")])
            certs = adif::parseTqslCertificates(std::string_view((const char *)data.bytes, data.length));
    std::stable_sort(certs.begin(), certs.end(), [](const adif::TqslCertificate &a, const adif::TqslCertificate &b) {
        return a.call != b.call ? a.call < b.call : a.expires > b.expires;
    });
    return certs;
}

namespace {

bool expired(const adif::TqslCertificate &c) { return !c.expires.empty() && c.expires < utcNow("%Y-%m-%d"); }

}  // namespace

std::string title(const adif::TqslCertificate &c) {
    return trf(expired(c) ? "{call} (serial {serial}, expired)" : "{call} (serial {serial})", {{"call", c.call}, {"serial", c.serial}});
}

std::string details(const adif::TqslCertificate &c) {
    const char *entity = c.dxcc ? adif::dxccEntityName(std::to_string(c.dxcc)) : nullptr;
    std::string out = entity ? std::to_string(c.dxcc) + " " + entity : c.dxcc ? std::to_string(c.dxcc) : std::string();
    std::string qsos = !c.qsoFrom.empty() && !c.qsoTo.empty() ? trf("QSOs {from} to {to}", {{"from", c.qsoFrom}, {"to", c.qsoTo}})
                       : !c.qsoFrom.empty()                  ? trf("QSOs from {date}", {{"date", c.qsoFrom}})
                       : !c.qsoTo.empty()                    ? trf("QSOs to {date}", {{"date", c.qsoTo}})
                                                             : std::string();
    if (!qsos.empty()) out += (out.empty() ? "" : ", ") + qsos;
    if (!c.expires.empty()) out += (out.empty() ? "" : ", ") + trf(expired(c) ? "expired {date}" : "valid until {date}", {{"date", c.expires}});
    return out;
}

State state(const adif::TqslCertificate &c) {
    NSString *saved = ADIFTqslPassphrase(ADIFString(c.call));
    switch (check(c, saved)) {
        case adif::TqslKeyCheck::Unlocked: return saved.length ? State::Ready : State::NoPassphrase;
        case adif::TqslKeyCheck::NoPassphrase: return State::NoPassphrase;
        case adif::TqslKeyCheck::Wrong: return State::NeedsPassphrase;
        case adif::TqslKeyCheck::NoKey: return State::NoKey;
        case adif::TqslKeyCheck::Unreadable: return State::Untestable;
    }
    return State::Untestable;
}

std::string describe(State s, const adif::TqslCertificate &c) {
    adif::i18n::Args args = {{"call", c.call}, {"serial", c.serial}};
    switch (s) {
        case State::Ready:
            return trf("The passphrase unlocks the {call} certificate (serial {serial}).", args) + " " + tr("It is kept in your Keychain.");
        case State::NoPassphrase: return trf("The {call} certificate has no passphrase: TQSL signs with it without asking.", args);
        case State::NeedsPassphrase: return trf("The {call} certificate has a passphrase: enter it.", args);
        case State::NoKey:
            return trf("This Mac has no key for the {call} certificate (serial {serial}), so the passphrase cannot be tested: TQSL signs with it "
                       "only where it was requested, or once its .p12 file is loaded in TQSL.",
                       args);
        case State::Untestable:
            return tr("The certificate's key is in a form ADIF Lint cannot test; if the passphrase is wrong, TQSL will ask for it.");
    }
    return {};
}

bool tqslInstalled() {
    std::string app = tqsl::application();
    return !app.empty() && app.find(".app/") != std::string::npos;
}

void openTqsl() {
    std::string app = tqsl::application();
    size_t at = app.find(".app/");
    if (app.empty() || at == std::string::npos) return;
    NSURL *url = [NSURL fileURLWithPath:ADIFString(app.substr(0, at + 4))];
    [NSWorkspace.sharedWorkspace openApplicationAtURL:url configuration:[NSWorkspaceOpenConfiguration configuration] completionHandler:nil];
}

}  // namespace tqslcert
