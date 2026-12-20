// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// A setting changed: see SettingChanged.h. Its parts: the post, reading what a post says, and the observers' filter.
#import "Foundation/SettingChanged.h"

#import "Foundation/Observe.h"

#include <algorithm>

NSNotificationName const ADIFSettingChangedNotification = @"ADIFSettingChanged";
NSString *const ADIFSettingChangesKey = @"changes";
NSString *const ADIFSettingKeysKey = @"keys";
NSString *const ADIFSettingMadeByKey = @"madeBy";

namespace adif::settings {

namespace {
__strong id gOrigin;  // the innermost From's
}  // namespace

#pragma mark - The post

void postChanges() {
    setTeller([](const std::vector<Change> &changes, unsigned madeBy) {
        NSMutableArray<NSValue *> *declared = [NSMutableArray arrayWithCapacity:changes.size()];
        NSMutableArray<NSString *> *keys = [NSMutableArray arrayWithCapacity:changes.size()];
        for (const Change &c : changes) {
            [declared addObject:[NSValue valueWithPointer:c.setting]];
            [keys addObject:@(c.key.c_str()) ?: @""];
        }
        NSDictionary *info = madeBy ? @{ADIFSettingChangesKey : declared, ADIFSettingKeysKey : keys, ADIFSettingMadeByKey : @(madeBy)}
                                    : @{ADIFSettingChangesKey : declared, ADIFSettingKeysKey : keys};
        [NSNotificationCenter.defaultCenter postNotificationName:ADIFSettingChangedNotification object:gOrigin userInfo:info];
    });
}

#pragma mark - What a post says

std::vector<const Spec *> changes(NSNotification *note) {
    std::vector<const Spec *> out;
    for (NSValue *v in note.userInfo[ADIFSettingChangesKey]) out.push_back((const Spec *)v.pointerValue);
    return out;
}

bool changed(NSNotification *note, std::initializer_list<const Spec *> which) {
    for (NSValue *v in note.userInfo[ADIFSettingChangesKey])
        if (std::find(which.begin(), which.end(), (const Spec *)v.pointerValue) != which.end()) return true;
    return false;
}

bool changedOf(NSNotification *note, Owner owner) {
    for (NSValue *v in note.userInfo[ADIFSettingChangesKey])
        if (((const Spec *)v.pointerValue)->owner == owner) return true;
    return false;
}

#pragma mark - Observing the changes of some declarations

namespace {
// The block, called only for a post that names one of `which`.
void (^only(std::initializer_list<const Spec *> which, void (^block)(NSNotification *)))(NSNotification *) {
    std::vector<const Spec *> mine(which);
    return ^(NSNotification *note) {
        for (NSValue *v in note.userInfo[ADIFSettingChangesKey])
            if (std::find(mine.begin(), mine.end(), (const Spec *)v.pointerValue) != mine.end()) return block(note);
    };
}
}  // namespace

id observe(std::initializer_list<const Spec *> which, id owner, void (^block)(NSNotification *note)) {
    return ui::observe(ADIFSettingChangedNotification, nil, owner, only(which, block));
}

id observeOnMain(std::initializer_list<const Spec *> which, id owner, void (^block)(NSNotification *note)) {
    return ui::observeOnMain(ADIFSettingChangedNotification, nil, owner, only(which, block));
}

#pragma mark - An origin

From::From(id origin) : _was(gOrigin) { gOrigin = origin; }
From::~From() { gOrigin = _was; }

}  // namespace adif::settings
