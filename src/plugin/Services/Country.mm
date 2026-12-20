// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The country table: see Country.h. Its parts: finding and loading a copy, the status line, and Update.
#import "Services/Country.h"
#import "Foundation/L10n.h"

#import "Services/Lookup.h"
#import "Foundation/PluginHost.h"

#include <dlfcn.h>

#include <fstream>
#include <sstream>
#include <string>

namespace {

adif::CountryTable gTable;
bool gLoaded = false;
std::string gSource;  // where the table came from, for the status line

std::string pluginDir() {
    Dl_info info{};
    if (!dladdr((const void *)&ADIFCountries, &info) || !info.dli_fname) return "";
    std::string p = info.dli_fname;
    return p.substr(0, p.find_last_of('/'));
}

std::string downloadedPath() {
    std::string dir = adifhost::configDir();
    return dir.empty() ? std::string() : dir + "/ADIFLint-cty.csv";
}

bool loadFile(const std::string &path) {
    std::ifstream in(path, std::ios::binary);
    if (!in) return false;
    std::stringstream ss;
    ss << in.rdbuf();
    adif::CountryTable t;
    if (!t.load(ss.str())) return false;
    gTable = std::move(t);
    return true;
}

}  // namespace

const adif::CountryTable &ADIFCountries(void) {
    if (!gLoaded) {
        gLoaded = true;
        std::string release = settings::countryRelease.get();
        if (loadFile(downloadedPath())) gSource = release.empty() ? tr("downloaded") : trf("{release}, downloaded", {{"release", release}});
        else if (loadFile(pluginDir() + "/cty.csv")) gSource = tr("installed with ADIF Lint");
    }
    return gTable;
}

NSString *ADIFCountryDataStatus(void) {
    const adif::CountryTable &t = ADIFCountries();
    if (t.empty()) return T(@"No country data: press Update to download AD1C's country file.");
    return [NSString stringWithFormat:T(@"%zu DXCC entities and prefixes (%s)."), t.entities(), gSource.c_str()];
}

void ADIFUpdateCountryData(void (^done)(BOOL ok, NSString *message)) {
    ADIFDownloadCountryData(^(NSString *csv, NSString *release, NSString *error) {
        if (error) {
            done(NO, error);
            return;
        }
        adif::CountryTable t;
        std::string problem;
        std::string text = csv.UTF8String ?: "";
        if (!t.load(text, &problem)) {
            done(NO, TF(@"The download was not a country file: {why}", @{@"why" : @(problem.c_str())}));
            return;
        }
        std::string path = downloadedPath();
        NSData *d = [NSData dataWithBytes:text.data() length:text.size()];
        if (path.empty() || ![d writeToFile:@(path.c_str()) atomically:YES]) {
            done(NO, T(@"Could not save the country file in the plugin config folder."));
            return;
        }
        settings::countryRelease.set(release.UTF8String ?: "");
        gTable = std::move(t);
        gLoaded = true;
        gSource = trf("{release}, downloaded", {{"release", release.UTF8String ?: ""}});
        done(YES, [NSString stringWithFormat:T(@"Updated to %@: %zu entities."), release, gTable.entities()]);
    });
}
