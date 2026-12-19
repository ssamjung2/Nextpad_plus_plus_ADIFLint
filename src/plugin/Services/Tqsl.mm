// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// TQSL on this Mac: see Tqsl.h and TqslInternal.h. Its parts: the application, TQSL's folder, and the files Upload to LoTW
// reads (its Station Locations, its certificates).
#import "Services/Tqsl.h"
#import "Services/TqslInternal.h"

#import <Foundation/Foundation.h>

#import "Foundation/PluginHost.h"
#import "Foundation/Strings.h"
#include "adif_qsl.h"

#include <unistd.h>

#include <cstdlib>

using namespace adifhost;

namespace tqsl {

// TQSL installs to /Applications/TrustedQSL/tqsl.app (older versions to /Applications/tqsl.app).
std::string tqslPath() {
    std::string p = settings::tqslPath.get();
    if (!p.empty()) return p;
    for (const char *c : {"/Applications/TrustedQSL/tqsl.app/Contents/MacOS/tqsl", "/Applications/tqsl.app/Contents/MacOS/tqsl"})
        if (access(c, X_OK) == 0) return c;
    return "";
}

namespace {

// TQSL's folder: $TQSLDIR, else ~/.tqsl (tqsllib's tqsl_init, see adif_qsl.h); older Mac builds used Application Support. The
// first of these holding `file` gives it. In the tests, ADIFLINT_TEST_TQSL_DIR alone.
std::vector<std::string> tqslFolders() {
    std::vector<std::string> dirs;
    if (const char *test = getenv("ADIFLINT_TEST_TQSL_DIR")) dirs.push_back(test);
    else {
        if (const char *env = getenv("TQSLDIR"); env && *env) dirs.push_back(env);
        dirs.push_back(ADIFStd(NSHomeDirectory()) + "/.tqsl");
        dirs.push_back(ADIFStd(NSHomeDirectory()) + "/Library/Application Support/TrustedQSL");
    }
    return dirs;
}

NSData *tqslFile(const char *file, std::string *path = nullptr) {
    for (const std::string &d : tqslFolders())
        if (NSData *data = [NSData dataWithContentsOfFile:ADIFString(d + "/" + file)]) {
            if (path) *path = d + "/" + file;
            return data;
        }
    return nil;
}

}  // namespace

std::vector<adif::TqslLocation> tqslStationData(std::string *file) {
    NSData *data = tqslFile("station_data", file);
    return data ? adif::parseStationData(std::string((const char *)data.bytes, data.length)) : std::vector<adif::TqslLocation>();
}

// Certificates only: the private keys in keys/ are read only by the station profiles' passphrase test (TqslCertificates.mm).
std::vector<std::string> tqslCertificates(std::string *file) {
    NSData *data = tqslFile("certs/user", file);
    return data ? adif::tqslCertificateCalls(std::string_view((const char *)data.bytes, data.length)) : std::vector<std::string>();
}

std::string folder() {
    for (const std::string &d : tqslFolders())
        if (access((d + "/certs/user").c_str(), R_OK) == 0) return d;
    return "";
}

std::string application() { return tqslPath(); }

std::vector<std::string> locationNames() {
    std::vector<std::string> out;
    for (const adif::TqslLocation &l : tqslStationData()) out.push_back(l.name);
    return out;
}

}  // namespace tqsl
