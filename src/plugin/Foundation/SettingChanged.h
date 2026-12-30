// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// A setting changed: the settings registry's one notification (adif_settings.h tells, this posts), and the plugin's way to observe
// the changes of its own declarations only.
//
// Notifications: ADIFSettingChangedNotification, posted for every declared value that changes, never for one written as it was.
// Threading:     posted at once on the main thread, in the turn of the write (or of a settings::Batch's end); observed as ui::observe
//                delivers, so each observer runs in that turn, in the order observers were added.
// See:           docs/design/WINDOWING_ARCHITECTURE.md, 10.5 "Read or write a setting".
#pragma once

#import <Foundation/Foundation.h>

#include "adif_settings.h"

#include <initializer_list>
#include <vector>

/// A declared value changed (or a Batch of them: a Reset's, a style's). Its object is the origin a settings::From named while the
/// change was made (nil: none); its userInfo names what changed (ADIFSettingChangesKey, ADIFSettingKeysKey) and, when a group's action
/// made it, which (ADIFSettingMadeByKey).
extern NSNotificationName const ADIFSettingChangedNotification;
/// userInfo: an NSArray of NSValue, each a `const adif::settings::Spec *`, in the order they first changed (settings::changes reads
/// them).
extern NSString *const ADIFSettingChangesKey;
/// userInfo: an NSArray of NSString, each change's key (a family's entry: the key made), in the same order.
extern NSString *const ADIFSettingKeysKey;
/// userInfo, for the changes a group's action made only: an NSNumber of its Groups bits (a Reset's kResetBy…; kKeptByStyle, an
/// operating style chosen or restored).
extern NSString *const ADIFSettingMadeByKey;

namespace adif::settings {

/// Posts the registry's changes as ADIFSettingChangedNotification: installed once, before the file is read (adifhost::loadSettings).
void postChanges();
/// The declarations `note` says changed, in order.
std::vector<const Spec *> changes(NSNotification *note);
/// Whether `note` says one of these declarations changed.
bool changed(NSNotification *note, std::initializer_list<const Spec *> which);
/// Whether `note` says a declaration of this owner changed.
bool changedOf(NSNotification *note, Owner owner);
/// Observes ADIFSettingChangedNotification for the changes of these declarations only (ui::observe, Foundation/Observe.h: at once on
/// the posting thread; with an owner, removed with it). The token removes it sooner.
id observe(std::initializer_list<const Spec *> which, id owner, void (^block)(NSNotification *note));
/// As observe, but delivered on the main queue (as ui::observeOnMain).
id observeOnMain(std::initializer_list<const Spec *> which, id owner, void (^block)(NSNotification *note));

/// While one lives, the changes made are posted with `origin` as the notification's object (the innermost's), so an observer can
/// tell its own changes, or another's, from the rest (Map Display's page names itself: the Map draws what the page changed).
class From {
  public:
    /// Makes `origin` the origin of the changes made until this ends.
    explicit From(id origin);
    /// The origin before this one again.
    ~From();
    From(const From &) = delete;
    From &operator=(const From &) = delete;

  private:
    id _was;
};

}  // namespace adif::settings

/// The settings registry, as the plugin's files name it (as Foundation/PluginHost.h names it too).
namespace settings = adif::settings;
