// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// Settings' status snapshot: whether each account's credential is saved and its username, and TQSL's certificates (each one's key
// state and saved passphrase) and Station Locations, read on a queue of its own when Settings opens, when the accounts change and
// after a save or remove, so that nothing on the main thread waits for the Keychain or TQSL while Settings opens or refreshes.
// Settings' pages read it, never the Keychain; the session keeps the last one, so a later open shows it at once and then the new one.
//
// Threading: requested and read on the main thread; made on a serial queue (one Keychain call at a time, as Apple's Security
//            framework, "Working with concurrency", asks), its result back on the main queue.
// See:       docs/design/ADIF-Lint-Settings-Redesign-Plan.md, 4.3 (R9 to R13).
#pragma once

#import <Foundation/Foundation.h>

#import "Services/Integrations.h"
#import "Services/TqslCertificates.h"

#include <string>
#include <vector>

namespace settingsstatus {

/// TQSL's side of a snapshot.
struct Certificates {
    std::vector<adif::TqslCertificate> list;  ///< TQSL's callsign certificates, as tqslcert::certificates() orders them
    std::vector<tqslcert::State> states;      ///< each one's key state, tested with the passphrase saved for its callsign, in that order
    std::vector<bool> passphrases;            ///< a passphrase saved for each one's callsign, in that order
    std::vector<std::string> locations;       ///< TQSL's Station Locations, by name
    bool installed = false;                   ///< TQSL's application found
};

/// What one moment saw: the accounts' credentials (asked of their attributes, never their secrets) and TQSL's files.
struct Snapshot {
    integrations::Credentials credentials;  ///< each account's credential: saved or not, and its username
    Certificates certificates;              ///< TQSL's certificates and Station Locations
    bool certificatesRead = false;  ///< false in one made by remember before any was read
};

/// A new snapshot, made on Settings' queue; the handler setArrived installed is told on the main queue when it is in. One asked
/// for while another is being made is made after it. Main thread.
void request();
/// An account's credential Settings just saved or removed, kept in the last snapshot at once (a new one is asked for), so that its
/// card shows it without waiting; a snapshot begun before it is dropped. Main thread.
void remember(const integrations::Integration &in, NSString *label, bool saved, NSString *user);
/// What Settings does when a snapshot arrives (its pages read it again). Main thread.
void setArrived(void (^arrived)(void));
/// For the tests: the session's snapshot dropped (and one being made, when it arrives), as before Settings first opened.
void forget();

/// integrations::listed as the last snapshot saw the credentials: nothing asked of the Keychain, and an account not known yet counted
/// as saved (its card says it is being checked). Main thread.
std::vector<integrations::Account> listed(integrations::Scope scope);
/// integrations::usable as the last snapshot saw the credentials (an account not known yet counted as saved). Main thread.
bool usable(const integrations::Account &a);
/// The account Look up uses (integrations::lookupAccount) as the last snapshot saw the credentials; nullptr: none. Main thread.
const integrations::Account *lookupAccount();
/// Why an account's capability can't be used now (integrations::unmet), as the last snapshot saw the credentials; nil: it can.
/// Main thread.
NSString *unmet(const integrations::Account &a, integrations::Capability c);
/// What the last snapshot knows of an account's credential; nullptr: not known yet.
const integrations::Saved *credential(const integrations::Integration &in, NSString *label);
/// The username of an integration's first usable account, as the last snapshot saw it (integrations::usableUser's answer; "" for one
/// not known yet), or nil.
NSString *accountUser(const char *integration);
/// TQSL's certificates as last read; nullptr: not read yet.
const Certificates *certificates();

}  // namespace settingsstatus
