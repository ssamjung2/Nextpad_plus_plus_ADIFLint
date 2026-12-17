// Pills (a status, a capability), the info button and the status line: what cards say of themselves.
#pragma once

#import <Cocoa/Cocoa.h>

// A state, as a capability pill shows it (and Sync Activity's sources, each by the state it is like).
typedef NS_ENUM(NSInteger, ADIFCapabilityState) {
    ADIFCapabilityReady,
    ADIFCapabilityActive,
    ADIFCapabilityNeeds,
    ADIFCapabilityOff,
};

namespace ui {

// A category's symbol in one colour, as System Settings draws its panes' icons (a capability pill's, the info button's).
NSImage *settingsGlyph(NSString *symbol, NSColor *colour, CGFloat pointSize);
// A state's own symbol, so that a state tells apart by its shape and not by its colour alone (Night Mode draws every window in
// red): ready an empty circle, in use a filled check, needs attention a filled triangle with its mark, off a circle with a minus.
// Each an SF Symbol of macOS 10.15.
NSString *stateSymbol(ADIFCapabilityState state);

}  // namespace ui

// A group's status in its heading: a capsule, green when what it covers is set up or on, faint otherwise.
@interface ADIFStatusPill : NSTextField
@property(nonatomic) BOOL positive;
@property(nonatomic) BOOL failed;  // a problem, in red; takes precedence over positive
/// Work under way (a download), in the accent colour: its text says what ("Downloading"), the colour that it is still going. Failed
/// takes precedence over it, and it over positive.
@property(nonatomic) BOOL busy;
+ (instancetype)pill;
@end

// A function an account's service does in ADIF Lint (Upload, Download, Confirmations...), as a pill with its symbol, its title and
// its state's symbol after the title: neutral when it is ready, green when it is in use (Look up's account), orange when something
// it needs is missing, faint and outlined when the account is off. VoiceOver says its title and its state in words. Its tooltip
// says where ADIF Lint does it, and what is missing.
@interface ADIFCapabilityPill : NSView
@property(nonatomic, copy) NSString *title, *symbol;
@property(nonatomic) ADIFCapabilityState state;
@property(nonatomic, readonly) NSImage *stateGlyph;  // its state's symbol in its colour, as drawn after its title
@property(nonatomic) uint32_t capability;  // adif::integrations::Capability
+ (instancetype)pillWithTitle:(NSString *)title symbol:(NSString *)symbol;
@end

// The i beside a card's explanation: its details (credits, licence, sources, instructions) show when the pointer rests on it,
// and stay open when it is clicked, until clicked again. VoiceOver names it by what it explains ("More information about Record
// spots"), and its help is the details.
@interface ADIFInfoButton : NSButton <NSPopoverDelegate>
@property(nonatomic, copy) NSString *details;
@property(nonatomic, copy) NSString *about;           // what it explains, by name (translated); nil: not named yet
@property(nonatomic, weak) NSTextField *aboutLabel;  // or the label naming it, read as it is then (a card's title, set later)
+ (instancetype)infoWithDetails:(NSString *)details;
@end

// A status line: hidden while it has nothing to say, so an empty one leaves no gap in its card.
@interface ADIFStatusLine : NSTextField
@end
