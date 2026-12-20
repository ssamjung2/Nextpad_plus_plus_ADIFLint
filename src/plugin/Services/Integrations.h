// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The integrations as the plugin runs them, over adif_integrations.h (what each service is: the catalog): the providers, the
// code behind each catalog entry, registered by the code that implements them; the accounts file; and each account's
// credential in the Keychain, never in a file.
//
// Files:         ADIFLint-integrations.json in the plugin config folder (accounts.schema.json): the accounts, their order and
//                switches. The first time it is read, the accounts 1.10 and earlier kept in ADIFLint.ini move into it.
// Keychain:      a generic password item per account in the login Keychain, named by the catalog's keychainService ("ADIF Lint:
//                QRZ.com Logbook", a logbook's account adding " W1AW"; never renamed). Test mode keeps them in memory.
// Notifications: ADIFAccountsChangedNotification.
// Threading:     the main thread, but for readCredentials, which any thread may call (Settings' status snapshot).
#pragma once

#import <Foundation/Foundation.h>

#include "adif_integrations.h"

#include <map>
#include <string>
#include <string_view>
#include <utility>
#include <vector>

/// Posted on the main thread when the accounts' list, order or switches change, after the accounts file is written (unless it
/// can't be read).
extern NSString *const ADIFAccountsChangedNotification;

namespace integrations {

// The core's types, by their short names here (adif_integrations.h).
/// An account in the accounts file: its integration's id, its label and its switch.
using adif::integrations::Account;
/// What an integration can do, a bit each (callbook lookups, uploads, imports…).
using adif::integrations::Capability;
/// A catalog entry: one service.
using adif::integrations::Integration;
/// Who sees an integration: Account (set up in Settings' Accounts) or Internal (never offered).
using adif::integrations::Scope;

#pragma mark - Providers

/// Tests a credential: `user` and `secret` stand in for the account's saved ones while the provider signs in with them (it
/// finds them through savedUser and savedSecret). Calls `done` on the main queue.
typedef void (^ADIFCredentialTest)(const Integration &integration, NSString *label, void (^done)(BOOL ok, NSString *message));

/// Why a capability can't be used now (TQSL not installed…), or nil when nothing of the provider's own stands in its way.
typedef NSString * (^ADIFCapabilityUnmet)(const Integration &integration, Capability capability);

/// The code behind a catalog entry (its "provider"), registered by the code that implements it.
struct Provider {
    std::string id;                    ///< the catalog's "provider"
    uint32_t implements = 0;           ///< the capabilities this build implements (adif::integrations::Capability)
    uint32_t withoutAccount = 0;       ///< of those, the ones that don't use the account (LoTW's upload is TQSL's)
    ADIFCredentialTest test = nil;     ///< nil: no sign-in test before saving
    ADIFCapabilityUnmet unmet = nil;   ///< nil: nothing beyond the account and its companions
};
/// Registers a provider, in place of one with the same id.
void registerProvider(const Provider &provider);
/// The provider with that id, or nullptr when none is registered. The built-in ones are registered on the first call.
const Provider *provider(std::string_view providerId);
/// Registers the providers of the services built in (defined in Lookup.mm); called once, by the first call of provider().
void registerBuiltinProviders();

/// The catalog entry with that id, or nullptr.
const Integration *find(std::string_view integrationId);
/// The catalog entry with that legacySource (the number ADIFSource and the settings of earlier versions use), or nullptr.
const Integration *forLegacySource(int source);
/// A catalog entry Settings can set up: its provider is registered (Settings offers no other).
bool supported(const Integration &in);
/// What it can do in this build: the catalog's capabilities its provider implements (0 with no provider). Settings offers
/// only these.
uint32_t capabilities(const Integration &in);
/// The integrations of a Settings page that can be set up, in the catalog's order.
std::vector<const Integration *> supportedIntegrations(Scope scope);

#pragma mark - Credentials

// An account is named by its integration and its label: "" or nil for the integration's first account, a logbook's callsign
// for another.

/// The username saved for an account, read from the Keychain item's attributes; a typed credential under test stands in. nil
/// when none; an API key's is "API key", a server's is its address.
NSString *savedUser(const Integration &in, NSString *label);
/// The secret saved for an account; a typed credential under test stands in. nil when none.
NSString *savedSecret(const Integration &in, NSString *label);
/// Saves an account's credential in the Keychain, replacing the one it had in place (an API key's username is "API key"; a
/// server's key may be empty). NO with `*error` set when a field is missing or the Keychain refuses it.
BOOL saveCredential(const Integration &in, NSString *user, NSString *secret, NSString *label, NSString **error);
/// Deletes an account's credential from the Keychain; YES also when it had none.
BOOL deleteCredential(const Integration &in, NSString *label);
/// Tests a typed credential before it is saved: it stands in for the saved one during the test only. Calls `done` on the main
/// queue; YES, saying so, for a provider with no sign-in test.
void testCredential(const Integration &in, NSString *label, NSString *user, NSString *secret, void (^done)(BOOL ok, NSString *message));
/// Whether a test's typed credential stands in for the account's now.
bool testing(const Integration &in, NSString *label);
/// Whether its credential is saved (a server's: its address), asked of the Keychain item's attributes, never its secret; a
/// typed credential under test stands in.
bool saved(const Integration &in, NSString *label);

/// What the Keychain says of an account's credential, asked of its attributes alone (never its secret).
struct Saved {
    bool saved = false;    ///< one is saved (a server's: its address)
    NSString *user = nil;  ///< its username: nil none; an API key's is "API key"
};

/// The accounts' credentials as one moment saw them (Settings' status snapshot), by account: what Settings shows while it opens, so
/// that nothing on the main thread waits for the Keychain. An account it doesn't hold is unknown.
class Credentials {
public:
    /// What was saved for the account, or nullptr when it wasn't asked.
    const Saved *find(const Integration &in, const std::string &label) const;
    /// Kept for the account: asked, or known from what was just saved or removed.
    void keep(const Integration &in, const std::string &label, Saved saved);
    /// Whether it holds no account.
    bool empty() const { return byService_.empty(); }

private:
    std::map<std::string, Saved> byService_;  // by Keychain service name
};
/// The accounts whose credentials Settings shows (each listed account, and each supported integration's first), to be asked on
/// another thread by readCredentials. Main thread.
std::vector<std::pair<const Integration *, std::string>> credentialsToRead();
/// Each of them asked of the Keychain, one query each, attributes only (a typed credential under test doesn't stand in). Any
/// thread: Settings asks it on a queue of its own while it opens, since SecItemCopyMatching blocks its caller (Apple's
/// SecItemCopyMatching, "Performance considerations", read 2026-11-22).
Credentials readCredentials(const std::vector<std::pair<const Integration *, std::string>> &accounts);

#pragma mark - Accounts

// Each change below is written to the accounts file (unless it can't be read) and posts ADIFAccountsChangedNotification.

/// The accounts file as saved, read again when it changes. A file this version can't read is left alone, and changes are not
/// written over it: problem() says so. Main thread.
const adif::integrations::Config &config();
/// Why the accounts file could not be read, or nil.
NSString *problem();

/// The accounts Settings lists on a page, in order: their integration supported and of that page, and a credential saved for
/// them.
std::vector<Account> listed(Scope scope);
/// Whether an account can be used: its credential saved, on, and its integration supported.
bool usable(const Account &a);
/// Whether an account is on; true for an account not in the file.
bool enabled(std::string_view integration, NSString *label);
/// Switches an account on or off (added to the file when it isn't there).
void setEnabled(std::string_view integration, NSString *label, bool on);
/// Its credential was just saved: listed at the end, on (where it was, if it was listed already).
void added(std::string_view integration, NSString *label);
/// Deletes an account's credential, and its place in the list.
void remove(std::string_view integration, NSString *label);
/// Puts the accounts in the order Settings shows them (integration, label); the others keep theirs, after them. Nothing is
/// written when the order is the same.
void setOrder(const std::vector<std::pair<std::string, std::string>> &shown);

/// The account Look up uses: the first usable one, in order, that looks up callsigns; nullptr when none.
const Account *lookupAccount();
/// The label of the account an integration's code uses when nothing chooses one (no log or station profile does, as
/// logbookLabel's do): its first usable account, in order. Empty for the integration's first account; nil when none is usable.
NSString *usableLabel(std::string_view integration);
/// That account's username (an API key's "API key", a server's address), or nil.
NSString *usableUser(std::string_view integration);
/// That account's secret, or nil.
NSString *usableSecret(std::string_view integration);

/// listed, as `known` saw the credentials, with no Keychain query: an account it doesn't hold counts as saved (Settings shows it
/// as being checked until it knows). Main thread.
std::vector<Account> listed(Scope scope, const Credentials &known);
/// usable, as `known` saw the credentials (an account it doesn't hold counts as saved). Main thread.
bool usable(const Account &a, const Credentials &known);
/// lookupAccount, as `known` saw the credentials (an account it doesn't hold counts as saved). Main thread.
const Account *lookupAccount(const Credentials &known);
/// Why an account's capability can't be used now, or nil when it can, as `known` saw the credentials: the account not set up or off
/// (unless the provider does it without the account), a companion account (catalog companionOf) missing or off for a capability both
/// list, or what the provider says.
NSString *unmet(const Account &account, Capability capability, const Credentials &known);
/// Whether a capability needs the account at all (LoTW's upload doesn't: TQSL signs it).
bool usesAccount(const Integration &in, Capability capability);
/// The label of the account a log's QSOs use with a per-logbook integration (QRZ.com Logbook, LoTW): the station profile's
/// choice (the profile for that callsign), else by the callsign (adif::integrations::logbookAccount). Empty for the
/// integration's first account; nil when none is usable.
NSString *logbookLabel(const Integration &in, NSString *call);

}  // namespace integrations
