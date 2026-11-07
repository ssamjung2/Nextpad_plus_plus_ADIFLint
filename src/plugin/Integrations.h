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
#pragma once

#import <Foundation/Foundation.h>

#include "adif_integrations.h"

#include <string>
#include <string_view>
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
    int legacySource = -1;             // the ADIFSource (Lookup.h) its code is reached by, or -1
    ADIFCredentialTest test = nil;     // nil: no sign-in test before saving
    ADIFCapabilityUnmet unmet = nil;   // nil: nothing beyond the account and its companions
};
void registerProvider(const Provider &provider);
const Provider *provider(std::string_view providerId);
void registerBuiltinProviders();  // Lookup.mm: the services ADIF Lint has always had

const adif::integrations::Catalog &catalog();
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
bool saved(const Integration &in, NSString *label);    // its credential is saved (a server's: its address)

// ── Accounts ──

std::string accountsPath();  // "" when Nextpad++ gives no config folder (the accounts are then kept in memory)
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

// Why an account's capability can't be used now, or nil when it can: the account not set up or off (unless the provider
// does it without the account), a companion account (catalog companionOf) missing or off for a capability both list, or
// what the provider says.
NSString *unmet(const Account &account, Capability capability);
// Whether it needs the account at all (LoTW's upload doesn't: TQSL signs it).
bool usesAccount(const Integration &in, Capability capability);
// The label of the account a log's QSOs use with a per-logbook integration (QRZ.com Logbook, LoTW):
// the station profile's choice (the profile for that callsign), else by the callsign
// (adif::integrations::logbookAccount). @"" for the integration's first account; nil when none is usable.
NSString *logbookLabel(const Integration &in, NSString *call);

}  // namespace integrations
