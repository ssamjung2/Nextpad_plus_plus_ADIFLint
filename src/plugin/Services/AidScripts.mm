// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// Operating Aids' scripts file: see AidScripts.h. Its parts: the file's path and the copy kept while its date and size
// stay the same, then reading, saving and showing.
#import "Services/AidScripts.h"

#import "Foundation/L10n.h"
#import "Foundation/PluginHost.h"
#import "Foundation/Strings.h"

#include <sys/stat.h>

using namespace adifhost;
namespace sc = adif::scripts;

namespace aidscripts {
namespace {

std::string scriptsPath() {
    std::string dir = configDir();
    return dir.empty() ? std::string() : dir + "/ADIFLint-scripts.adi";
}

struct {
    std::vector<sc::Script> list;
    bool loaded = false;
    time_t mtime = -1;
    off_t size = -1;
} cache;

void (^gShownChanged)(void) = nil;  // setShownChangedHandler's

}  // namespace

std::vector<sc::Script> all() {
    std::string path = scriptsPath();
    struct stat st{};
    bool there = !path.empty() && stat(path.c_str(), &st) == 0;
    time_t mtime = there ? st.st_mtime : -1;
    off_t size = there ? st.st_size : -1;
    if (!cache.loaded || mtime != cache.mtime || size != cache.size) {
        std::string text;
        if (there)
            if (NSData *data = [NSData dataWithContentsOfFile:ADIFString(path)]) text.assign((const char *)data.bytes, data.length);
        cache.list = sc::load(text);
        cache.loaded = true, cache.mtime = mtime, cache.size = size;
    }
    return cache.list;
}

void save(const std::vector<sc::Script> &list) {
    std::string path = scriptsPath();
    cache.list = sc::load(sc::fileText(list, ADIFLINT_VERSION, ""));  // as it reads back: each built-in's changed mark worked out again
    cache.loaded = true;
    if (!path.empty()) {
        std::string text = sc::fileText(list, ADIFLINT_VERSION, utcNow("%Y%m%d %H%M%S"));
        [[NSData dataWithBytes:text.data() length:text.size()] writeToFile:ADIFString(path) options:NSDataWritingAtomic error:nil];
        struct stat st{};
        if (stat(path.c_str(), &st) == 0) cache.mtime = st.st_mtime, cache.size = st.st_size;
    }
    scriptsChanged();
}

void setShown(const std::string &id, bool shown) {
    std::vector<sc::Script> list = all();
    for (sc::Script &s : list)
        if (s.id == id) s.shown = shown;
    save(list);
    if (gShownChanged) gShownChanged();  // Edit Scripts' list follows (Tools/Scripts)
}

std::string titleOf(const sc::Script &s) {
    const sc::Script *b = sc::findBuiltIn(s.id);
    return b && s.title == b->title ? tr(s.title.c_str()) : s.title;
}

std::string textOf(const sc::Script &s) {
    const sc::Script *b = sc::findBuiltIn(s.id);
    return b && b->words && s.text == b->text ? tr(s.text.c_str()) : s.text;
}

void setShownChangedHandler(void (^handler)(void)) { gShownChanged = handler; }

}  // namespace aidscripts
