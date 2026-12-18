// The plugin's side of adif_integrations.h: the providers (the code behind each catalog entry),
// the accounts file, and the credentials in the Keychain.
//
//   catalog    adif::integrations::builtinCatalog(): what each service is (data/integrations/catalog.json)
//   providers  registered here by the code that implements them (Lookup.mm's registerBuiltinProviders);
//              Settings offers a catalog entry only when its provider is registered, and only the
//              capabilities both the catalog and the provider name
//   accounts   ADIFLint-integrations.json in the plugin config folder (accounts.schema.json): which
//              services are set up, in what order, on or off. Moved there from ADIFLint.ini the first
//              time it is read (the ini's accounts=, accountOn<n>= and lookupDefault= keys are then removed)
//
// Credentials are generic password items in the login Keychain named by the catalog's
// keychainService ("ADIF Lint: QRZ.com Logbook", a logbook's account adding " W1AW"), never in a
// file. Test mode (ADIFLINT_FAKE_LOOKUP_DIR set) keeps them in memory, every integration starting
// with a "TEST" account.
//
// Threading: the main thread, but for readCredentials, which any thread may call (Settings asks it on a queue of its own while it
// opens: SecItemCopyMatching blocks its caller, Apple's SecItemCopyMatching, "Performance considerations", read 2026-11-22).
// Whether a credential is saved is asked of its attributes, never its secret.
#pragma once

#import <Foundation/Foundation.h>

#include "adif_integrations.h"

#include <map>
#include <string>
#include <string_view>
#include <utility>
#include <vector>

extern NSString *const ADIFAccountsChangedNotification;  // the accounts' list, order or switches changed

namespace integrations {

using adif::integrations::Account;
using adif::integrations::Capability;
using adif::integrations::Integration;
using adif::integrations::Scope;

// ── Providers ──

// Tests a credential: `user` and `secret` stand in for the account's saved ones while the provider
// signs in with them (they are found by savedUser and savedSecret). Completion on the main queue.
typedef void (^ADIFCredentialTest)(const Integration &integration, NSString *label, void (^done)(BOOL ok, NSString *message));

// Why a capability can't be used now (TQSL not installed...), or nil when nothing of the provider's own stands in its way.
typedef NSString * (^ADIFCapabilityUnmet)(const Integration &integration, Capability capability);

struct Provider {
    std::string id;                    // the catalog's "provider"
    uint32_t implements = 0;           // the capabilities this build implements (adif::integrations::Capability)
    uint32_t withoutAccount = 0;       // of those, the ones that don't use the account (LoTW's upload is TQSL's)
    ADIFCredentialTest test = nil;     // nil: no sign-in test before saving
    ADIFCapabilityUnmet unmet = nil;   // nil: nothing beyond the account and its companions
};
void registerProvider(const Provider &provider);
const Provider *provider(std::string_view providerId);
void registerBuiltinProviders();  // Lookup.mm: the services ADIF Lint has always had

const Integration *find(std::string_view integrationId);
const Integration *forLegacySource(int source);
// A catalog entry Settings can set up: its provider is registered.
bool supported(const Integration &in);
// What it can do in this build: the catalog's capabilities its provider implements.
uint32_t capabilities(const Integration &in);
// The integrations of a Settings page that can be set up, in the catalog's order.
std::vector<const Integration *> supportedIntegrations(Scope scope);

// ── Credentials ──

NSString *savedUser(const Integration &in, NSString *label);    // nil when none (an API key's is "API key")
NSString *savedSecret(const Integration &in, NSString *label);  // nil when none
BOOL saveCredential(const Integration &in, NSString *user, NSString *secret, NSString *label, NSString **error);
BOOL deleteCredential(const Integration &in, NSString *label);
// Test a typed credential before it is saved; it stands in for the saved one during the test only.
void testCredential(const Integration &in, NSString *label, NSString *user, NSString *secret, void (^done)(BOOL ok, NSString *message));
bool testing(const Integration &in, NSString *label);  // a test's typed credential stands in now
bool saved(const Integration &in, NSString *label);    // its credential is saved (a server's: its address), asked of its attributes

/// What the Keychain says of an account's credential, asked of its attributes alone (never its secret): whether one is saved (a
/// server's: its address), and its username (nil none; an API key's is "API key").
struct Saved {
    bool saved = false;
    NSString *user = nil;
};

/// The accounts' credentials as one moment saw them (Settings' status snapshot), by account: what Settings shows while it opens, so
/// that nothing on the main thread waits for the Keychain. An account it doesn't hold is unknown.
class Credentials {
public:
    /// What was saved for the account, or nullptr when it wasn't asked.
    const Saved *find(const Integration &in, const std::string &label) const;
    /// Kept for the account: asked, or known from what was just saved or removed.
    void keep(const Integration &in, const std::string &label, Saved saved);
    bool empty() const { return byService_.empty(); }

private:
    std::map<std::string, Saved> byService_;  // by Keychain service name
};
/// The accounts whose credentials Settings shows (each listed account, and each supported integration's first), to be asked on
/// another thread by readCredentials. Main thread.
std::vector<std::pair<const Integration *, std::string>> credentialsToRead();
/// Each of them asked of the Keychain, one query each, attributes only (a typed credential under test doesn't stand in). Any thread.
Credentials readCredentials(const std::vector<std::pair<const Integration *, std::string>> &accounts);

// ── Accounts ──

// As saved, read again when the file changes. A file this version can't read is left alone, and
// changes are not written over it: problem() says so.
const adif::integrations::Config &config();
NSString *problem();  // why the accounts file could not be read, or nil

// The accounts Settings lists on a page, in order: their integration supported and of that page,
// and a credential saved for them.
std::vector<Account> listed(Scope scope);
// An account whose credential is saved and that is on (and its integration supported).
bool usable(const Account &a);
bool enabled(std::string_view integration, NSString *label);  // true for an account not in the file
void setEnabled(std::string_view integration, NSString *label, bool on);
// Its credential was just saved: listed at the end, on (where it was, if it was listed already).
void added(std::string_view integration, NSString *label);
// Its credential deleted, and its place in the list.
void remove(std::string_view integration, NSString *label);
// The accounts as Settings shows them, in this order; the others keep theirs, after them.
void setOrder(const std::vector<std::pair<std::string, std::string>> &shown);

// The account Look up uses: the first usable one, in order, that looks up callsigns. nullptr: none.
const Account *lookupAccount();
// The account an integration's code uses when nothing chooses one (no log or station profile does, as logbookLabel's do): its
// first usable account, in order. nil when it has none; else its label (@"" for the integration's first account), and that
// account's username (an API key's "API key", a server's address) and secret.
NSString *usableLabel(std::string_view integration);
NSString *usableUser(std::string_view integration);
NSString *usableSecret(std::string_view integration);

/// listed, usable and lookupAccount as `known` saw the credentials, with no Keychain query: an account it doesn't hold counts as saved
/// (Settings shows it as being checked until it knows). Main thread.
std::vector<Account> listed(Scope scope, const Credentials &known);
bool usable(const Account &a, const Credentials &known);
const Account *lookupAccount(const Credentials &known);
/// Why an account's capability can't be used now, or nil when it can, as `known` saw the credentials: the account not set up or off
/// (unless the provider does it without the account), a companion account (catalog companionOf) missing or off for a capability both
/// list, or what the provider says.
NSString *unmet(const Account &account, Capability capability, const Credentials &known);
// Whether it needs the account at all (LoTW's upload doesn't: TQSL signs it).
bool usesAccount(const Integration &in, Capability capability);
// The label of the account a log's QSOs use with a per-logbook integration (QRZ.com Logbook, LoTW):
// the station profile's choice (the profile for that callsign), else by the callsign
// (adif::integrations::logbookAccount). @"" for the integration's first account; nil when none is usable.
NSString *logbookLabel(const Integration &in, NSString *call);

}  // namespace integrations
