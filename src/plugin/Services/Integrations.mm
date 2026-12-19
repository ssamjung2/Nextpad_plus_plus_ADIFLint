// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The integrations as the plugin runs them: see Integrations.h. Its parts: the providers registered, where credentials are
// kept (the Keychain, or test mode's store in memory), the accounts file read and written, and the interface: providers,
// credentials and accounts.
#import "Services/Integrations.h"

#import "Foundation/L10n.h"
#import "Foundation/MainThread.h"
#import "Services/Station.h"
#import "Foundation/Strings.h"
#import "Foundation/Signposts.h"
#include "Foundation/PluginHost.h"

#import <Security/Security.h>

#include <algorithm>
#include <cstdlib>
#include <functional>
#include <mutex>
#include <sys/stat.h>

NSString *const ADIFAccountsChangedNotification = @"ADIFAccountsChangedNotification";

namespace integrations {

namespace ai = adif::integrations;

namespace {

#pragma mark - The providers registered

std::vector<Provider> &providerList() {
    static std::vector<Provider> list;
    return list;
}

void ensureProviders() {
    static bool registered = false;
    if (registered) return;
    registered = true;
    registerBuiltinProviders();
}

const ai::Catalog &catalog() { return ai::builtinCatalog(); }

#pragma mark - Where credentials are kept

bool fakeMode() {
    const char *d = getenv("ADIFLINT_FAKE_LOOKUP_DIR");
    return d && *d;
}

// Test mode's stand-in for a Keychain that refuses (locked, and its unlock cancelled): every query finds nothing, as a refused
// SecItemCopyMatching does. Set by the harness while it checks what Settings shows then.
bool fakeRefusing() {
    const char *r = getenv("ADIFLINT_TEST_KEYCHAIN_REFUSES");
    return r && *r;
}

// The in-memory stores below (a typed credential under test; test mode's credentials) are read on Settings' queue as well as the
// main thread: each use holds this.
std::mutex &storeLock() {
    static std::mutex m;
    return m;
}

// An account's Keychain item: the integration's keychainService, and the logbook's callsign for an account that has one.
NSString *service(const Integration &in, NSString *label) {
    NSString *name = ADIFString(in.keychainService);
    return label.length ? [name stringByAppendingFormat:@" %@", label] : name;
}

// A typed credential under test stands in for the saved one, for that test only (testCredential).
NSMutableDictionary<NSString *, NSArray<NSString *> *> *candidates() {
    static NSMutableDictionary *store;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ store = [NSMutableDictionary dictionary]; });
    return store;
}

// Test mode: an in-memory store instead of the Keychain, every integration starting with a TEST account. Each also holds a second
// account's credential, labelled TEST2, which no account uses until a test lists it in the accounts file: Settings can't add a second
// account to an integration that has only one, and the tests need two to show which one a request signs in with.
NSMutableDictionary<NSString *, NSArray<NSString *> *> *fakeStore() {
    static NSMutableDictionary *store;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        store = [NSMutableDictionary dictionary];
        for (const Integration &in : ai::builtinCatalog().integrations) {
            store[service(in, nil)] = @[ @"TEST", @"test" ];
            store[service(in, @"TEST2")] = @[ @"TEST2", @"test2" ];
        }
    });
    return store;
}

NSDictionary *keychainQuery(const Integration &in, NSString *label, id returnKey) {
    return @{
        (__bridge id)kSecClass : (__bridge id)kSecClassGenericPassword,
        (__bridge id)kSecAttrService : service(in, label),
        returnKey : @YES,
        (__bridge id)kSecMatchLimit : (__bridge id)kSecMatchLimitOne,
    };
}

#pragma mark - The accounts file

struct Store {
    ai::Config config;
    bool loaded = false;
    std::string path;      // the file it was read from: "" until Nextpad++ gives a config folder
    bool readable = true;  // false: the file could not be read, so nothing is written over it
    NSString *problem = nil;
    time_t mtime = -1;
    off_t size = -1;
} store;

NSString *labelOrNil(const std::string &label) { return label.empty() ? nil : ADIFString(label); }

// A typed credential under test, standing in for the saved one (nil: none).
NSArray<NSString *> *candidate(const Integration &in, NSString *label) {
    std::lock_guard<std::mutex> hold(storeLock());
    return candidates()[service(in, label)];
}

Saved savedCredential(const Integration &in, NSString *label);  // below

// A credential is saved: a secret; for a server the user runs, its address (its key may be empty). Asked of its attributes, never
// its secret.
bool hasSecret(const Integration &in, const std::string &label) {
    if (NSArray<NSString *> *typed = candidate(in, labelOrNil(label)))
        return (in.credential == ai::CredentialKind::Server ? typed.firstObject : typed.lastObject).length > 0;
    return savedCredential(in, labelOrNil(label)).saved;
}

// Whether a credential is saved for an account: from the Keychain, or as a snapshot saw it.
using Has = std::function<bool(const Integration &in, const std::string &label)>;

std::string accountsPath();  // below

bool write() {
    if (!store.readable) return false;
    std::string path = accountsPath();
    if (path.empty()) return true;  // no config folder: kept in memory
    std::string text = ai::configJson(store.config);
    NSData *data = [NSData dataWithBytes:text.data() length:text.size()];
    if (![data writeToFile:ADIFString(path) options:NSDataWritingAtomic error:nil]) return false;
    struct stat st{};
    if (stat(path.c_str(), &st) == 0) store.mtime = st.st_mtime, store.size = st.st_size;
    return true;
}

// Each supported integration's first account whose credential is saved but which the file doesn't list (saved by an earlier
// version after the file was made): listed after the others, on.
bool adoptSaved() {
    bool changed = false;
    for (const Integration &in : ai::builtinCatalog().integrations) {
        if (!supported(in) || store.config.find(in.id, "") || testing(in, nil) || !hasSecret(in, "")) continue;
        store.config.accounts.push_back({in.id, "", true});
        changed = true;
    }
    return changed;
}

void load() {
    std::string path = accountsPath();
    struct stat st{};
    bool exists = !path.empty() && stat(path.c_str(), &st) == 0;
    // Read again when the file changed, or when the config folder appeared (Nextpad++ may give it only once it is ready).
    if (store.loaded && path == store.path && (exists ? st.st_mtime == store.mtime && st.st_size == store.size : store.mtime == -1)) return;
    store.loaded = true;
    store.path = path;
    store.readable = true;
    store.problem = nil;
    store.mtime = -1, store.size = -1;
    if (!exists) {
        // The first time: the accounts 1.10 and earlier kept in ADIFLint.ini move here, and its keys go once they are written.
        store.config = ai::migrate(
            ai::builtinCatalog(), settings::readerOf({&settings::accounts.spec, &settings::lookupDefault.spec, &settings::accountOn.spec()}),
            [](const Integration &in, const std::string &label) { return hasSecret(in, label); });
        adoptSaved();  // and the integrations ADIFLint.ini never numbered, whose credentials are saved
        if (!path.empty() && write()) settings::removeMoved(settings::Owner::accounts);
        return;
    }
    store.mtime = st.st_mtime, store.size = st.st_size;
    NSData *data = [NSData dataWithContentsOfFile:ADIFString(path)];
    std::vector<std::string> problems;
    ai::Config parsed;
    if (data && ai::parseConfig(std::string_view((const char *)data.bytes, data.length), &parsed, &problems)) {
        store.config = parsed;
        for (const std::string &p : problems) NSLog(@"ADIF Lint: %s: %s", path.c_str(), p.c_str());
        if (adoptSaved()) write();
        return;
    }
    // Not one this version can read (broken, or a newer version's): left alone. Settings lists the
    // accounts whose credentials are saved, and says why changes are not kept.
    store.readable = false;
    store.problem = ADIFString(problems.empty() ? std::string("unreadable") : problems.front());
    store.config = ai::migrate(
        ai::builtinCatalog(), [](const std::string &) { return std::string(); },
        [](const Integration &in, const std::string &label) { return hasSecret(in, label); });
}

void changed() {
    write();
    [[NSNotificationCenter defaultCenter] postNotificationName:ADIFAccountsChangedNotification object:nil];
}

}  // namespace

#pragma mark - Providers

void registerProvider(const Provider &p) {
    auto &list = providerList();
    auto it = std::find_if(list.begin(), list.end(), [&](const Provider &o) { return o.id == p.id; });
    if (it != list.end()) *it = p;
    else list.push_back(p);
}

const Provider *provider(std::string_view providerId) {
    ensureProviders();
    for (const Provider &p : providerList())
        if (p.id == providerId) return &p;
    return nullptr;
}

const Integration *find(std::string_view integrationId) { return catalog().find(integrationId); }

const Integration *forLegacySource(int source) { return catalog().findLegacy(source); }

bool supported(const Integration &in) { return provider(in.provider) != nullptr; }

uint32_t capabilities(const Integration &in) {
    const Provider *p = provider(in.provider);
    return p ? in.capabilities & p->implements : 0;
}

std::vector<const Integration *> supportedIntegrations(Scope scope) {
    std::vector<const Integration *> out;
    for (const Integration &in : catalog().integrations)
        if (in.scope == scope && supported(in)) out.push_back(&in);
    return out;
}

#pragma mark - Credentials

NSString *savedUser(const Integration &in, NSString *label) {
    SIGNPOST_INTERVAL_FOR(signposts::settings(), "savedUser", in.id.c_str());
    if (NSArray<NSString *> *typed = candidate(in, label)) return typed.firstObject;
    if (fakeMode()) {
        if (fakeRefusing()) return nil;
        std::lock_guard<std::mutex> hold(storeLock());
        return fakeStore()[service(in, label)].firstObject;
    }
    CFTypeRef result = NULL;
    if (SecItemCopyMatching((__bridge CFDictionaryRef)keychainQuery(in, label, (__bridge id)kSecReturnAttributes), &result) != errSecSuccess
        || !result)
        return nil;
    NSDictionary *attrs = CFBridgingRelease(result);
    return attrs[(__bridge id)kSecAttrAccount];
}

NSString *savedSecret(const Integration &in, NSString *label) {
    SIGNPOST_INTERVAL_FOR(signposts::settings(), "savedSecret", in.id.c_str());
    if (NSArray<NSString *> *typed = candidate(in, label)) return typed.lastObject;
    if (fakeMode()) {
        if (fakeRefusing()) return nil;
        std::lock_guard<std::mutex> hold(storeLock());
        return fakeStore()[service(in, label)].lastObject;
    }
    CFTypeRef result = NULL;
    if (SecItemCopyMatching((__bridge CFDictionaryRef)keychainQuery(in, label, (__bridge id)kSecReturnData), &result) != errSecSuccess || !result)
        return nil;
    NSData *data = CFBridgingRelease(result);
    return [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
}

BOOL deleteCredential(const Integration &in, NSString *label) {
    if (fakeMode()) {
        std::lock_guard<std::mutex> hold(storeLock());
        [fakeStore() removeObjectForKey:service(in, label)];
        return YES;
    }
    NSDictionary *match = @{
        (__bridge id)kSecClass : (__bridge id)kSecClassGenericPassword,
        (__bridge id)kSecAttrService : service(in, label),
    };
    OSStatus st = SecItemDelete((__bridge CFDictionaryRef)match);
    return st == errSecSuccess || st == errSecItemNotFound;
}

BOOL saveCredential(const Integration &in, NSString *user, NSString *secret, NSString *label, NSString **error) {
    if (in.credential == ai::CredentialKind::ApiKey) user = @"API key";
    if (in.credential == ai::CredentialKind::Server) secret = secret ?: @"";  // a server may need no key
    if (!user.length || (!secret.length && in.credential != ai::CredentialKind::Server)) {
        if (error) *error = in.credential == ai::CredentialKind::Server ? T(@"Enter the server's address.") : T(@"Enter both fields.");
        return NO;
    }
    if (fakeMode()) {
        std::lock_guard<std::mutex> hold(storeLock());
        fakeStore()[service(in, label)] = @[ user, secret ];
        return YES;
    }
    // One credential per account, replaced in place: SecItemUpdate keeps the old item until the new one is written, so a refused
    // write (a locked Keychain whose unlock is cancelled) leaves the old credential and its access as they were, and a read on the
    // status snapshot's queue sees the old one or the new one. An account with none yet is added (SecItem.h; Apple's "Updating and
    // deleting keychain items": errSecItemNotFound when nothing matches).
    NSDictionary *match = @{
        (__bridge id)kSecClass : (__bridge id)kSecClassGenericPassword,
        (__bridge id)kSecAttrService : service(in, label),
    };
    NSDictionary *values = @{
        (__bridge id)kSecAttrAccount : user,
        (__bridge id)kSecAttrLabel : service(in, label),
        (__bridge id)kSecValueData : [secret dataUsingEncoding:NSUTF8StringEncoding],
    };
    OSStatus st = SecItemUpdate((__bridge CFDictionaryRef)match, (__bridge CFDictionaryRef)values);
    if (st == errSecItemNotFound) {
        NSMutableDictionary *item = [match mutableCopy];
        [item addEntriesFromDictionary:values];
        st = SecItemAdd((__bridge CFDictionaryRef)item, NULL);
    }
    if (st != errSecSuccess && error) {
        NSString *msg = CFBridgingRelease(SecCopyErrorMessageString(st, NULL));
        *error = msg ?: [NSString stringWithFormat:T(@"Keychain error %d"), (int)st];
    }
    return st == errSecSuccess;
}

bool testing(const Integration &in, NSString *label) { return candidate(in, label) != nil; }

namespace {

// One Keychain query of an account's credential, its attributes only (a typed credential under test doesn't stand in). Any
// thread.
Saved savedCredential(const Integration &in, NSString *label) {
    SIGNPOST_INTERVAL_FOR(signposts::settings(), "savedCredential", in.id.c_str());
    Saved out;
    bool server = in.credential == ai::CredentialKind::Server;
    if (fakeMode()) {
        if (fakeRefusing()) return out;
        NSArray<NSString *> *kept;
        {
            std::lock_guard<std::mutex> hold(storeLock());
            kept = fakeStore()[service(in, label)];
        }
        out.user = kept.firstObject;
        out.saved = (server ? kept.firstObject : kept.lastObject).length > 0;
        return out;
    }
    CFTypeRef result = NULL;
    if (SecItemCopyMatching((__bridge CFDictionaryRef)keychainQuery(in, label, (__bridge id)kSecReturnAttributes), &result) != errSecSuccess
        || !result)
        return out;
    NSDictionary *attrs = CFBridgingRelease(result);
    out.user = attrs[(__bridge id)kSecAttrAccount];
    out.saved = server ? out.user.length > 0 : true;  // its secret is saved with it: Save never keeps an empty one (but a server's key)
    return out;
}

}  // namespace

const Saved *Credentials::find(const Integration &in, const std::string &label) const {
    auto it = byService_.find(ADIFStd(service(in, labelOrNil(label))));
    return it == byService_.end() ? nullptr : &it->second;
}

void Credentials::keep(const Integration &in, const std::string &label, Saved saved) {
    byService_[ADIFStd(service(in, labelOrNil(label)))] = saved;
}

std::vector<std::pair<const Integration *, std::string>> credentialsToRead() {
    std::vector<std::pair<const Integration *, std::string>> out;
    auto add = [&](const Integration *in, const std::string &label) {
        if (!in || !supported(*in)) return;
        for (const auto &o : out)
            if (o.first == in && o.second == label) return;
        out.emplace_back(in, label);
    };
    for (const Account &a : config().accounts) add(find(a.integration), a.label);
    for (const Integration &in : catalog().integrations) add(&in, "");
    return out;
}

Credentials readCredentials(const std::vector<std::pair<const Integration *, std::string>> &accounts) {
    Credentials out;
    for (const auto &[in, label] : accounts) out.keep(*in, label, savedCredential(*in, labelOrNil(label)));
    return out;
}

bool saved(const Integration &in, NSString *label) {
    SIGNPOST_INTERVAL_FOR(signposts::settings(), "saved", in.id.c_str());
    return hasSecret(in, ADIFStd(label ?: @""));
}

void testCredential(const Integration &in, NSString *label, NSString *user, NSString *secret, void (^done)(BOOL ok, NSString *message)) {
    if (in.credential == ai::CredentialKind::ApiKey) user = @"API key";
    if (in.credential == ai::CredentialKind::Server) secret = secret ?: @"";
    if (!user.length || (!secret.length && in.credential != ai::CredentialKind::Server)) {
        NSString *why = in.credential == ai::CredentialKind::Server ? T(@"Enter the server's address.") : T(@"Enter both fields.");
        dispatch_async(dispatch_get_main_queue(), ^{ done(NO, why); });
        return;
    }
    const Provider *p = provider(in.provider);
    NSString *name = ADIFString(in.name);
    if (!p || !p->test) {
        dispatch_async(dispatch_get_main_queue(), ^{
            done(YES, [NSString stringWithFormat:T(@"Saved. %@ has no sign-in test; the first upload checks it."), T(name)]);
        });
        return;
    }
    NSString *key = service(in, label);
    NSArray<NSString *> *typed = @[ user, secret ];
    {
        std::lock_guard<std::mutex> hold(storeLock());
        candidates()[key] = typed;
    }
    p->test(in, label, ^(BOOL ok, NSString *message) {
        {
            std::lock_guard<std::mutex> hold(storeLock());
            if (candidates()[key] == typed) [candidates() removeObjectForKey:key];  // a later test's stays
        }
        done(ok, message);
    });
}

#pragma mark - Accounts

namespace {

// "" when Nextpad++ gives no config folder (the accounts are then kept in memory).
std::string accountsPath() {
    std::string dir = adifhost::configDir();
    return dir.empty() ? std::string() : dir + "/ADIFLint-integrations.json";
}

}  // namespace

const ai::Config &config() {
    ADIF_ASSERT_MAIN("the accounts file read (integrations::config)");
    load();
    return store.config;
}

NSString *problem() {
    load();
    return store.readable ? nil : store.problem;
}

namespace {

std::vector<Account> listedWith(Scope scope, const Has &has) {
    std::vector<Account> out;
    for (const Account &a : config().accounts) {
        const Integration *in = find(a.integration);
        if (in && in->scope == scope && supported(*in) && has(*in, a.label)) out.push_back(a);
    }
    return out;
}

bool usableWith(const Account &a, const Has &has) {
    const Integration *in = find(a.integration);
    return in && a.enabled && supported(*in) && has(*in, a.label);
}

const Account *lookupWith(const Has &has) {
    return ai::lookupAccount(config(), catalog(), [&](const Account &a) {
        const Integration *in = find(a.integration);
        return in && (capabilities(*in) & ai::kCallbookLookup) && usableWith(a, has);
    });
}

NSString *unmetWith(const Account &a, Capability c, const Has &has) {
    const Integration *in = find(a.integration);
    const Provider *p = in ? provider(in->provider) : nullptr;
    if (!in || !p || !(capabilities(*in) & c)) return T(@"This version of ADIF Lint can't do that with it.");
    if (usesAccount(*in, c)) {
        if (!has(*in, a.label)) return T(@"Its credentials aren't saved.");
        if (!a.enabled) return T(@"The account is off: switch it on to use it.");
        // A companion (DxQSO's station token and its vendor token): what both do needs both.
        for (const Integration &other : catalog().integrations) {
            bool partner = other.companionOf == in->id || in->companionOf == other.id;
            if (!partner || !other.has(c) || !supported(other)) continue;
            bool have = std::any_of(config().accounts.begin(), config().accounts.end(),
                                    [&](const Account &b) { return b.integration == other.id && usableWith(b, has); });
            if (!have) return TF(@"It needs your {name} account too: add it with Add…, or switch it on.", @{@"name" : T(ADIFString(other.name))});
        }
    }
    return p->unmet ? p->unmet(*in, c) : nil;
}

// As `known` saw it: an account it didn't ask counts as saved.
Has knownHas(const Credentials &known) {
    return [&known](const Integration &in, const std::string &label) {
        const Saved *s = known.find(in, label);
        return s ? s->saved : true;
    };
}

}  // namespace

std::vector<Account> listed(Scope scope) { return listedWith(scope, hasSecret); }
std::vector<Account> listed(Scope scope, const Credentials &known) { return listedWith(scope, knownHas(known)); }

bool usable(const Account &a) { return usableWith(a, hasSecret); }
bool usable(const Account &a, const Credentials &known) { return usableWith(a, knownHas(known)); }

bool enabled(std::string_view integration, NSString *label) {
    const Account *a = config().find(integration, ADIFStd(label ?: @""));
    return !a || a->enabled;
}

void setEnabled(std::string_view integration, NSString *label, bool on) {
    load();
    std::string l = ADIFStd(label ?: @"");
    if (Account *a = store.config.find(integration, l)) a->enabled = on;
    else store.config.accounts.push_back({std::string(integration), l, on});
    changed();
}

void added(std::string_view integration, NSString *label) {
    load();
    std::string l = ADIFStd(label ?: @"");
    if (Account *a = store.config.find(integration, l)) a->enabled = true;
    else store.config.accounts.push_back({std::string(integration), l, true});
    changed();
}

void remove(std::string_view integration, NSString *label) {
    load();
    if (const Integration *in = find(integration)) deleteCredential(*in, label);
    std::string l = ADIFStd(label ?: @"");
    auto &list = store.config.accounts;
    list.erase(std::remove_if(list.begin(), list.end(), [&](const Account &a) { return a.same(integration, l); }), list.end());
    changed();
}

void setOrder(const std::vector<std::pair<std::string, std::string>> &shown) {
    load();
    std::vector<Account> order;
    for (const auto &item : shown) {
        const Account *a = store.config.find(item.first, item.second);
        if (a && std::none_of(order.begin(), order.end(), [&](const Account &o) { return o.same(item.first, item.second); })) order.push_back(*a);
    }
    for (const Account &a : store.config.accounts)
        if (std::none_of(order.begin(), order.end(), [&](const Account &o) { return o.same(a.integration, a.label); })) order.push_back(a);
    bool same = order.size() == store.config.accounts.size() &&
                std::equal(order.begin(), order.end(), store.config.accounts.begin(),
                           [](const Account &x, const Account &y) { return x.same(y.integration, y.label); });
    if (same) return;
    store.config.accounts = order;
    changed();
}

const Account *lookupAccount() { return lookupWith(hasSecret); }
const Account *lookupAccount(const Credentials &known) { return lookupWith(knownHas(known)); }

NSString *usableLabel(std::string_view integration) {
    for (const Account &a : config().accounts)
        if (a.integration == integration && usable(a)) return ADIFString(a.label);
    return nil;
}

NSString *usableUser(std::string_view integration) {
    const Integration *in = find(integration);
    NSString *label = in ? usableLabel(integration) : nil;
    return label ? savedUser(*in, label) : nil;
}

NSString *usableSecret(std::string_view integration) {
    const Integration *in = find(integration);
    NSString *label = in ? usableLabel(integration) : nil;
    return label ? savedSecret(*in, label) : nil;
}

bool usesAccount(const Integration &in, Capability c) {
    const Provider *p = provider(in.provider);
    return !(p && (p->withoutAccount & c));
}

NSString *unmet(const Account &a, Capability c, const Credentials &known) { return unmetWith(a, c, knownHas(known)); }

NSString *logbookLabel(const Integration &in, NSString *call) {
    std::string c = ADIFStd(call ?: @""), link;
    adif::StationProfile profile;
    if (station::profileForCall(c, &profile)) link = profile.link(in.id);
    const Account *a = ai::logbookAccount(config(), in.id, c, link, [](const Account &acc) { return usable(acc); });
    return a ? ADIFString(a->label) : nil;
}

}  // namespace integrations
