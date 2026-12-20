// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// Online-service integrations, in three layers kept apart: the catalog, what each service is (how it signs in, what it can
// do, which hosts it talks to: data/integrations/catalog.json, compiled in; catalog.schema.json); the providers, the code
// that talks to it, registered by the plugin (src/plugin/Services/Integrations.h), Settings offering a catalog entry only
// when its provider is registered; and the accounts, the user's (ADIFLint-integrations.json in the plugin config folder;
// accounts.schema.json). Plain C++17: it reads and checks the catalog and the accounts file, writes the latter, moves the
// accounts ADIFLint.ini kept in earlier versions, and decides which account a lookup or a logbook uses.
//
// Settings:  accounts, accountOn<n>[:LABEL] and lookupDefault, read only to move them (stored keys: never renamed).
// Keychain:  each account's username and secret, under its integration's keychainService ("ADIF Lint: …", never renamed).
#pragma once

#include <cstdint>
#include <functional>
#include <string>
#include <string_view>
#include <vector>

namespace adif::integrations {

// MARK: - The catalog

/// What an integration can do. The catalog names them ("callbook.lookup"…).
enum Capability : uint32_t {
    kCallbookLookup = 1u << 0,    ///< A callsign's name, QTH, grid… (Enrich Log, New QSO's Look up).
    kLogbookUpload = 1u << 1,     ///< QSOs sent to the service's log.
    kLogbookImport = 1u << 2,     ///< Your QSOs read back from it.
    kQslConfirmations = 1u << 3,  ///< Confirmations (QSLs) read from it.
    kQslSigning = 1u << 4,        ///< Signs QSOs for another service (TQSL for LoTW).
    kAwardsStatus = 1u << 5,      ///< Award progress or credits read from it.
    kSpotsRead = 1u << 6,         ///< Its spots shown.
    kSpotsPost = 1u << 7,         ///< Spots posted to it.
    kMapQsos = 1u << 8,           ///< The QSOs you log shown on its map (a live display, not a log).
};
/// Every capability, in the order an account's card shows its pills.
inline constexpr Capability kCapabilities[] = {kCallbookLookup, kLogbookUpload, kLogbookImport, kQslConfirmations, kAwardsStatus,
                                               kSpotsRead,      kSpotsPost,     kMapQsos,       kQslSigning};
/// A capability's bit from its catalog name; 0 for a name the catalog may not use.
uint32_t capabilityBit(std::string_view name);
/// A capability's catalog name: "callbook.lookup".
const char *capabilityName(Capability c);

/// Who sees an integration: Account, set up in Settings' Accounts; Internal, never offered, only read.
enum class Scope { Account, Internal };
/// How many accounts an integration has: one, or one for each logbook (labelled by its callsign).
enum class Multiplicity { Single, PerLogbook };
/// What an account's credential is: a user name and a secret; a secret alone; or the address of a server the user runs and
/// a key it may not need.
enum class CredentialKind { Password, ApiKey, Server };

/// A catalog entry: one service.
struct Integration {
    std::string id;        ///< "qrz-logbook": never changed once released.
    std::string provider;  ///< The implementation the plugin registers for it.
    std::string name;      ///< "QRZ.com Logbook".
    std::string category;  ///< Add Account's group: callbook, logbook, qsl, activity, display or signing.
    Scope scope = Scope::Account;  ///< Offered in Settings' Accounts, or only read.
    uint32_t capabilities = 0;     ///< Its Capability bits.
    std::vector<std::pair<Capability, std::string>> uses;  ///< Where ADIF Lint uses a capability, when its own wording doesn't fit.
    std::string companionOf;  ///< Another integration this credential works with ("dxqso"), or "".
    Multiplicity accounts = Multiplicity::Single;  ///< One account, or one for each logbook.
    CredentialKind credential = CredentialKind::Password;  ///< What its credential is.
    std::string userLabel;    ///< "Username", "Email", "Callsign"; "" for an API key.
    std::string secretLabel;  ///< "Password", "API key", "Upload code".
    bool canTest = false;     ///< It offers Test Sign-In.
    std::string protocol;     ///< https-xml, https-form, https-adif, https-rest-json, tqsl-cli.
    std::vector<std::string> hosts;  ///< The hosts it talks to, lower case.
    std::string website;             ///< Its https:// address.
    std::string keychainService;     ///< Its Keychain items' name: "ADIF Lint: QRZ.com Logbook".
    int legacySource = -1;           ///< Its number in the account settings ADIFLint.ini kept in earlier versions, or -1.
    std::string checked;             ///< When its entry was checked against the service: YYYY-MM-DD.
    std::string symbol, purpose, help;  ///< Its card's SF Symbol, its line, and its help text.

    /// It has the capability.
    bool has(Capability c) const { return (capabilities & c) != 0; }
    /// Its "uses" note for c, or "".
    std::string use(Capability c) const;
    /// It has an account for each logbook.
    bool manyAccounts() const { return accounts == Multiplicity::PerLogbook; }
};

/// The catalog, read.
struct Catalog {
    int version = 0;                        ///< catalogVersion: 1.
    std::vector<Integration> integrations;  ///< In the catalog's order.
    /// The integration with this id; nullptr when none.
    const Integration *find(std::string_view id) const;
    /// The integration with this legacySource; nullptr when none (or `source` is negative).
    const Integration *findLegacy(int source) const;
};

/// Reads a catalog and checks it against catalog.schema.json's rules (required members, ids, known capabilities,
/// categories and protocols, unique ids and Keychain names, HTTPS websites). An entry that breaks one is left out and
/// *problems says why; false when the text is not a catalog at all.
bool parseCatalog(std::string_view json, Catalog *out, std::vector<std::string> *problems);
/// data/integrations/catalog.json as it was built in.
std::string_view builtinCatalogJson();
/// The built-in catalog, read once.
const Catalog &builtinCatalog();

// MARK: - The user's accounts

/// An account in the accounts file.
struct Account {
    std::string integration;  ///< A catalog id; one this version doesn't know is kept, not shown.
    std::string label;        ///< A logbook's callsign for a PerLogbook integration; "" for its first account.
    bool enabled = true;      ///< On.
    /// It is this integration's account with this label.
    bool same(std::string_view i, std::string_view l) const { return integration == i && label == l; }
};

/// The accounts file's schemaVersion, the one this version reads and writes.
inline constexpr int kAccountsSchemaVersion = 1;
/// The accounts file's $schema.
inline constexpr const char *kAccountsSchemaUrl =
    "https://raw.githubusercontent.com/ssamjung2/Nextpad_plus_plus_ADIFLint/main/data/integrations/accounts.schema.json";

/// The accounts file, read.
struct Config {
    std::vector<Account> accounts;  ///< In the order Settings lists them.
    /// The account of this integration with this label; nullptr when none.
    const Account *find(std::string_view integration, std::string_view label) const;
    /// The account of this integration with this label, to change; nullptr when none.
    Account *find(std::string_view integration, std::string_view label);
};

/// A logbook's callsign as an account label: A-Z, 0-9, '/' and '-', 1 to 16 characters.
bool validLabel(std::string_view label);

/// Reads ADIFLint-integrations.json. An account that breaks the schema (no integration, a bad label, a second one for the
/// same integration and label) is left out and *problems says why; false when the text is not an accounts file, or is a
/// newer version's (it is then left alone, never overwritten).
bool parseConfig(std::string_view json, Config *out, std::vector<std::string> *problems);
/// The file's text: two-space indents, one account a line, a newline at the end.
std::string configJson(const Config &config);

/// The accounts ADIFLint.ini kept in earlier versions: "accounts" (their order: "0,2,3:W1AW"), "accountOn<n>[:LABEL]"
/// ("0" for off) and "lookupDefault" (the callbook Look up started with), numbered by each integration's legacySource.
/// Only the accounts `saved` says have a credential in the Keychain are kept; one saved but missing from the order follows,
/// as Settings listed it. The lookup default moves ahead of the other callbooks, since in the accounts file the order
/// decides it.
Config migrate(const Catalog &catalog, const std::function<std::string(const std::string &key)> &setting,
               const std::function<bool(const Integration &, const std::string &label)> &saved);
/// A key of ADIFLint.ini's that migrate() reads (removed from it once the accounts file is written).
bool isLegacyKey(std::string_view key);

// MARK: - Choosing an account

/// Whether an account can be used: on, its integration known, its credential saved.
using Usable = std::function<bool(const Account &)>;

/// The account Look up uses: the first usable one, in order, whose integration looks up callsigns; nullptr when none.
const Account *lookupAccount(const Config &config, const Catalog &catalog, const Usable &usable);

/// The account a logbook's QSOs use with a PerLogbook integration, for the log of `call`: the station profile's choice
/// (`profileLink`: an account's label, or "*" for the integration's unlabelled first account), when that account is usable;
/// else the account labelled `call`; else the first account; else any other, in order. nullptr when none is usable.
const Account *logbookAccount(const Config &config, std::string_view integration, std::string_view call, std::string_view profileLink,
                              const Usable &usable);

}  // namespace adif::integrations
