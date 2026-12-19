// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// Settings' Editor page (key "editor"): how the editor checks, colours and completes what you type, and the Record Panel, a switch
// each, set through the shell's adifhost::setEditorOption.
//
// Settings:    autoValidate, colour, autocomplete, countCharacters, recordPanel (stored keys: never renamed).
// Identifiers: settings.editor (.validate, .colour, .autocomplete, .characters), settings.recordpanel.switch.
#pragma once

#import "Settings/SettingsPage.h"

/// Settings' Editor page.
@interface ADIFEditorPage : ADIFSettingsPage
/// The editor's four switches shown as they are set (refreshSettingsOptions, whenever one changes; the menu can change them too).
- (void)setEditorValidate:(BOOL)validate colour:(BOOL)colour autocomplete:(BOOL)autocomplete characters:(BOOL)characters;
/// The Record Panel's switch shown as the panel is: on while it shows (it can also be closed from its own close button).
- (void)setRecordPanel:(BOOL)on;
@end
