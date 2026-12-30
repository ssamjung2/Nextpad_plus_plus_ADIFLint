// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The control factories: labels, fields, pop-ups, checkboxes and buttons made alike, each title, placeholder and tip in the
// user's language (L10n.h) unless a function says otherwise, and the blocks that controls, views and menu items run.
//
// See: docs/design/WINDOWING_ARCHITECTURE.md, 10.5 "Make a control".
#pragma once

#import <Cocoa/Cocoa.h>

/// A label for an option row, its text translated (a text the tables don't have, a call or a file name, shows as it is).
NSTextField *ADIFLabel(NSString *text);
/// A wrapping label, empty, that never asks for more width than it is given: it wraps at the width it is laid out at. A plain
/// wrapping label asks for its whole text on one line, and in a console frame (a scroll view that grows to what its content needs,
/// Windowing/Console.mm) that widens the window past what is seen.
NSTextField *ADIFWrappingLabel(void);
/// An empty text field `width` points wide, its placeholder translated.
NSTextField *ADIFTextField(NSString *placeholder, CGFloat width);
/// A pop-up button of `items`, each translated.
NSPopUpButton *ADIFPopup(NSArray<NSString *> *items);
/// A checkbox, its title translated, on or off.
NSButton *ADIFCheckbox(NSString *title, BOOL on);
/// A combo box of `items` (as given, not translated) `width` points wide, that completes what is typed.
NSComboBox *ADIFComboBox(NSArray<NSString *> *items, CGFloat width);
/// What ADIFSuggestAsYouType asks: for the part being typed, the [value, shown] pairs to list.
typedef NSArray<NSArray<NSString *> *> * (^ADIFSuggestBlock)(NSString *part);
/// Makes `box` suggest as you type: `suggest` gets the part after the last comma (what is being typed) and gives [value, shown]
/// pairs to list; choosing one puts its value in place of that part, so a list ("US-1234,US-5678") is built one at a time, and
/// typing the start of a value completes it. The combo box keeps the source.
void ADIFSuggestAsYouType(NSComboBox *box, ADIFSuggestBlock suggest);

/// Runs `block` when the control sends its action (a pop-up's choice, a checkbox's click, a search field's text…), in place of
/// its target and action. The control keeps the block alive.
void ADIFOnAction(NSControl *control, void (^block)(void));
/// Runs `block` on a click on a view that isn't a control (a label, say), through a click gesture recogniser the view keeps.
void ADIFOnClick(NSView *view, void (^block)(void));
/// Runs `block` when the menu item is chosen, in place of its target and action. The item keeps the block alive.
void ADIFBlockMenuItem(NSMenuItem *item, void (^block)(void));

/// A checkbox whose title wraps to the width it is given (Auto Layout sets the width; its height follows), for narrow panels.
@interface ADIFWrappingCheckbox : NSButton
/// A wrapping checkbox, its title translated, sending `action` to `target`.
+ (instancetype)boxWithTitle:(NSString *)title target:(id)target action:(SEL)action;
@end

namespace ui {

/// A push button, its title and tip in the user's language, that runs `action` (the Map's bars and panes).
NSButton *smallButton(NSString *title, NSString *tip, void (^action)(void));
/// A pull-down menu's button: its title (the menu's first item) and tip in the user's language. The caller adds the menu's items.
NSPopUpButton *pullDown(NSString *title, NSString *tip);
/// A recessed button showing a system symbol, or `fallback`'s text where the system has none, for Auto Layout. `tip` is shown
/// as it is given (not translated), and is the symbol's description for VoiceOver.
NSButton *symbolButton(NSString *symbol, NSString *fallback, NSString *tip, id target, SEL action);
/// A label in the Headline text style (bold), its text translated: a list's heading.
NSTextField *heading(NSString *text);
/// A wrapping label in a text style's font (Theme.h: theme::small(), theme::body()…) and a colour, its text translated; one with no
/// text is a status line (ADIFStatusLine, Pills.h), hidden until it has something to say.
NSTextField *wrapping(NSString *text, NSFont *font, NSColor *color);
/// A small heading in capitals, semibold and faint (the parts of a Sync pipeline's card), its text translated.
NSTextField *syncHeading(NSString *text);
/// A menu's heading over a group of its items (HIG, Menus: title-style capitalization), its title as given: a section header
/// (NSMenuItem's sectionHeaderWithTitle:, macOS 14 and later), else a disabled item. Neither is a command: it has no action.
NSMenuItem *menuHeading(NSString *title);

}  // namespace ui
