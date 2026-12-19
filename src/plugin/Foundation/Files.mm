// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// Files read and written whole, and the parts of a path's name: see Files.h.
#import "Foundation/Files.h"
#import "Foundation/L10n.h"
#import "Foundation/Strings.h"

#include <sys/stat.h>

#include <fstream>
#include <sstream>

namespace files {

std::string fileName(const std::string &path) {
    size_t slash = path.find_last_of('/');
    return slash == std::string::npos ? path : path.substr(slash + 1);
}

std::string stem(const std::string &name) {
    size_t dot = name.find_last_of('.');
    return dot == std::string::npos || dot == 0 ? name : name.substr(0, dot);
}

bool writeFile(const std::string &path, const std::string &data, std::string *error) {
    NSData *d = [NSData dataWithBytes:data.data() length:data.size()];
    NSError *err = nil;
    if ([d writeToFile:ADIFString(path) options:NSDataWritingAtomic error:&err]) return true;
    if (error) *error = ADIFStd(err.localizedDescription ?: T(@"could not write the file"));
    return false;
}

bool readFile(const std::string &path, size_t limit, std::string *out, std::string *error) {
    struct stat st{};
    if (stat(path.c_str(), &st) != 0) {
        if (error) *error = trf("cannot read {file}", {{"file", fileName(path)}});
        return false;
    }
    if ((size_t)st.st_size > limit) {
        if (error) *error = trf("{file} is larger than {size} MB", {{"file", fileName(path)}, {"size", std::to_string(limit >> 20)}});
        return false;
    }
    std::ifstream in(path, std::ios::binary);
    if (!in) {
        if (error) *error = trf("cannot read {file}", {{"file", fileName(path)}});
        return false;
    }
    std::ostringstream ss;
    ss << in.rdbuf();
    *out = ss.str();
    return true;
}

}  // namespace files
