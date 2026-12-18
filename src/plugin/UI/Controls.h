// The control factories: labels, fields, pop-ups, checkboxes and buttons made alike, and blocks that controls run.
#pragma once

#import <Cocoa/Cocoa.h>

// Small controls for option rows.
NSTextField *ADIFLabel(NSString *text);
// A wrapping label that never asks for more width than it is given: it wraps at the width it is laid
// out at. A plain wrapping label asks for its whole text on one line, and in a console frame (a scroll
// view that grows to what its content needs, Console.mm) that widens the window past what is seen.
NSTextField *ADIFWrappingLabel(void);
NSTextField *ADIFTextField(NSString *placeholder, CGFloat width);
NSPopUpButton *ADIFPopup(NSArray<NSString *> *items);
NSButton *ADIFCheckbox(NSString *title, BOOL on);
NSComboBox *ADIFComboBox(NSArray<NSString *> *items, CGFloat width);
// A combo box that suggests as you type: `suggest` gets the part after the last comma (what is
// being typed) and gives [value, shown] pairs to list; choosing one puts its value in place of
// that part, so a list ("US-1234,US-5678") is built one at a time, and typing the start of a
// value completes it. The combo box keeps the source.
typedef NSArray<NSArray<NSString *> *> * (^ADIFSuggestBlock)(NSString *part);
void ADIFSuggestAsYouType(NSComboBox *box, ADIFSuggestBlock suggest);

// Run `block` when the control sends its action (popup choice, checkbox click,
// search text...). The control keeps the block alive.
void ADIFOnAction(NSControl *control, void (^block)(void));
// A click on a view that isn't a control (a label, say) runs the block.
void ADIFOnClick(NSView *view, void (^block)(void));
// The same for a menu item.
void ADIFBlockMenuItem(NSMenuItem *item, void (^block)(void));

// Narrow panels' building blocks.
// A checkbox whose title wraps to the width it is given (Auto Layout sets the width; its height
// follows).
@interface ADIFWrappingCheckbox : NSButton
+ (instancetype)boxWithTitle:(NSString *)title target:(id)target action:(SEL)action;  // the title is translated
@end

namespace ui {

// A push button, its title and tip in the user's language, that runs `action` (the Map's toolbars and panels).
NSButton *smallButton(NSString *title, NSString *tip, void (^action)(void));
// A pull-down menu's button: its title (the menu's first item) and tip in the user's language.
NSPopUpButton *pullDown(NSString *title, NSString *tip);
// A recessed button showing a system symbol, or `fallback`'s text where the system has none, for Auto Layout. `tip` is shown
// as it is given.
NSButton *symbolButton(NSString *symbol, NSString *fallback, NSString *tip, id target, SEL action);
// A bold label: a list's heading.
NSTextField *heading(NSString *text);
/// A wrapping label in a text style's font (Theme.h: theme::small(), theme::body()…) and a colour; one with no text is a status line,
/// hidden until it has something to say.
NSTextField *wrapping(NSString *text, NSFont *font, NSColor *color);
// A small heading in capitals, semibold and faint (the parts of a Sync pipeline's card).
NSTextField *syncHeading(NSString *text);
/// A menu's heading over a group of its items (HIG, Menus: title-style capitalization), its title as given: a section header (NSMenuItem's
/// sectionHeaderWithTitle:, macOS 14 and later), else a disabled item, as headings were before. Neither is a command: it has no action.
NSMenuItem *menuHeading(NSString *title);

}  // namespace ui
