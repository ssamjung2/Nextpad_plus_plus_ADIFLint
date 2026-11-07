// Online-service integrations, in three layers kept apart:
//
//   the catalog    what each service is: how it signs in, what it can do, which hosts it talks to
//                  (data/integrations/catalog.json, compiled in; its schema catalog.schema.json);
//   the providers  the code that talks to it, registered by the plugin (src/plugin/Integrations.mm);
//                  Settings offers a catalog entry only when its provider is registered;
//   the accounts   the user's: which services are set up, in what order, on or off
//                  (ADIFLint-integrations.json in the plugin config folder; accounts.schema.json).
//
// Credentials are in neither file: each account's username and secret are in the login Keychain,
// under its integration's keychainService. This file is plain C++17 with no platform code: it
// reads and checks the catalog and the accounts file, writes the latter, moves the settings that
// ADIFLint.ini kept before, and decides which account a lookup or a logbook uses.
#pragma once

#include <cstdint>
#include <functional>
#include <string>
#include <string_view>
#include <vector>

namespace adif::integrations {

// What an integration can do. The catalog names them ("callbook.lookup"...).
enum Capability : uint32_t {
    kCallbookLookup = 1u << 0,    // a callsign's name, QTH, grid... (Enrich, New QSO's Look up)
    kLogbookUpload = 1u << 1,     // QSOs sent to the service's log
    kLogbookImport = 1u << 2,     // your QSOs read back from it
    kQslConfirmations = 1u << 3,  // confirmations (QSLs) read from it
    kQslSigning = 1u << 4,        // signs QSOs for another service (TQSL for LoTW)
    kAwardsStatus = 1u << 5,      // award progress or credits read from it
    kSpotsRead = 1u << 6,         // its spots shown
    kSpotsPost = 1u << 7,         // spots posted to it
    kMapQsos = 1u << 8,           // the QSOs you log shown on its map (a live display, not a log)
};
// Every capability, in the order an account's card shows its pills.
inline constexpr Capability kCapabilities[] = {kCallbookLookup, kLogbookUpload, kLogbookImport, kQslConfirmations, kAwardsStatus,
                                               kSpotsRead,      kSpotsPost,     kMapQsos,       kQslSigning};
uint32_t capabilityBit(std::string_view name);  // 0 for a name the catalog may not use
const char *capabilityName(Capability c);       // "callbook.lookup"

enum class Scope { Account, Internal };             // set up in Settings' Accounts; or never offered, only read
enum class Multiplicity { Single, PerLogbook };     // one account, or one for each logbook (labelled by its callsign)
// A user name and a secret; a secret alone; or the address of a server the user runs and a key it may not need.
enum class CredentialKind { Password, ApiKey, Server };

struct Integration {
    std::string id;        // "qrz-logbook": never changed once released
    std::string provider;  // the implementation the plugin registers for it
    std::string name;      // "QRZ.com Logbook"
    std::string category;  // callbook, logbook, qsl, signing: Add Account's groups
    Scope scope = Scope::Account;
    uint32_t capabilities = 0;
    std::vector<std::pair<Capability, std::string>> uses;  // where ADIF Lint uses a capability, when its own wording doesn't fit
    std::string companionOf;  // another integration this credential works with ("clublog"), or ""
    Multiplicity accounts = Multiplicity::Single;
    CredentialKind credential = CredentialKind::Password;
    std::string userLabel;    // "Username", "Email", "Callsign"; "" for an API key
    std::string secretLabel;  // "Password", "API key", "Upload code"
    bool canTest = false;     // Test Sign-In
    std::string protocol;     // https-xml, https-form, https-adif, https-rest-json, tqsl-cli
    std::vector<std::string> hosts;
    std::string website;
    std::string keychainService;  // "ADIF Lint: QRZ.com Logbook"
    int legacySource = -1;        // its number in ADIFLint.ini's account settings before this file, or -1
    std::string checked;          // YYYY-MM-DD
    std::string symbol, purpose, help;

    bool has(Capability c) const { return (capabilities & c) != 0; }
    std::string use(Capability c) const;  // its "uses" note for c, or ""
    bool manyAccounts() const { return accounts == Multiplicity::PerLogbook; }
};

struct Catalog {
    int version = 0;
    std::vector<Integration> integrations;
    const Integration *find(std::string_view id) const;
    const Integration *findLegacy(int source) const;
};

// Reads a catalog and checks it against catalog.schema.json's rules (required members, ids, known
// capabilities, categories and protocols, unique ids and Keychain names, HTTPS websites). An entry
// that breaks one is left out and *problems says why; false when the text is not a catalog at all.
bool parseCatalog(std::string_view json, Catalog *out, std::vector<std::string> *problems);
// data/integrations/catalog.json as it was built in.
std::string_view builtinCatalogJson();
const Catalog &builtinCatalog();

// ── The user's accounts ──

struct Account {
    std::string integration;  // a catalog id; one this version doesn't know is kept, not shown
    std::string label;        // a logbook's callsign for a PerLogbook integration; "" for its first account
    bool enabled = true;
    bool same(std::string_view i, std::string_view l) const { return integration == i && label == l; }
};

inline constexpr int kAccountsSchemaVersion = 1;
inline constexpr const char *kAccountsSchemaUrl =
    "https://raw.githubusercontent.com/ssamjung2/Nextpad_plus_plus_ADIFLint/main/data/integrations/accounts.schema.json";

struct Config {
    std::vector<Account> accounts;  // in the order Settings lists them
    const Account *find(std::string_view integration, std::string_view label) const;
    Account *find(std::string_view integration, std::string_view label);
};

// A logbook's callsign as an account label: A-Z, 0-9, '/' and '-', 1 to 16 characters.
bool validLabel(std::string_view label);

// Reads ADIFLint-integrations.json. An account that breaks the schema (no integration, a bad label,
// a second one for the same integration and label) is left out and *problems says why; false when
// the text is not an accounts file (it is then left alone, never overwritten).
bool parseConfig(std::string_view json, Config *out, std::vector<std::string> *problems);
// The file's text: two-space indents, one account a line, a newline at the end.
std::string configJson(const Config &config);

// The accounts ADIFLint.ini kept before this file: "accounts" (their order: "0,2,3:W1AW"),
// "accountOn<n>[:LABEL]" ("0" for off) and "lookupDefault" (the callbook Look up started with),
// numbered by each integration's legacySource. Only accounts `saved` says have a credential in the
// Keychain are kept; one saved but missing from the order follows, as Settings listed it. The
// lookup default moves ahead of the other callbooks, since the order now decides it.
Config migrate(const Catalog &catalog, const std::function<std::string(const std::string &key)> &setting,
               const std::function<bool(const Integration &, const std::string &label)> &saved);
// A key of ADIFLint.ini's that migrate() reads (removed from it once the accounts file is written).
bool isLegacyKey(std::string_view key);

using Usable = std::function<bool(const Account &)>;  // on, its integration known, its credential saved

// The account Look up uses: the first usable one, in order, whose integration looks up callsigns.
const Account *lookupAccount(const Config &config, const Catalog &catalog, const Usable &usable);

// The account a logbook's QSOs use with a PerLogbook integration, for the log of `call`:
//   the station profile's choice (`profileLink`: an account's label, or "*" for the integration's
//   unlabelled first account), when that account is usable; else the account labelled `call`;
//   else the first account; else any other, in order. nullptr when none is usable.
const Account *logbookAccount(const Config &config, std::string_view integration, std::string_view call, std::string_view profileLink,
                              const Usable &usable);

}  // namespace adif::integrations
