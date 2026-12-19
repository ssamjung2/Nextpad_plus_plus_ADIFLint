// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// Pills (a status, a capability), the info button and the status line: what cards say of themselves (Settings' cards, mostly).
// A state is told by a symbol and in words as well as by colour (Night Mode draws every window in red).
#pragma once

#import <Cocoa/Cocoa.h>

/// A state, as a capability pill shows it (and Sync Activity's sources, each by the state it is like).
typedef NS_ENUM(NSInteger, ADIFCapabilityState) {
    ADIFCapabilityReady,   ///< ready to use: neutral
    ADIFCapabilityActive,  ///< in use: green
    ADIFCapabilityNeeds,   ///< something it needs is missing: orange
    ADIFCapabilityOff,     ///< off: faint and outlined
};

namespace ui {

/// A category's symbol in one colour, `pointSize` points, as System Settings draws its panes' icons (a capability pill's, the info
/// button's). An empty image when the system has no such symbol.
NSImage *settingsGlyph(NSString *symbol, NSColor *colour, CGFloat pointSize);
/// A state's own SF Symbol (macOS 10.15), so that a state tells apart by its shape and not by its colour alone (Night Mode draws
/// every window in red): ready an empty circle, in use a filled check, needs attention a filled triangle with its mark, off a
/// circle with a minus.
NSString *stateSymbol(ADIFCapabilityState state);

}  // namespace ui

/// A group's status in its heading: a capsule with its text, green when what it covers is set up or on, faint otherwise; red
/// when failed, the accent colour when busy. The caller sets its text.
@interface ADIFStatusPill : NSTextField
/// What it covers is set up or on: green.
@property(nonatomic) BOOL positive;
/// A problem, in red; takes precedence over busy and positive.
@property(nonatomic) BOOL failed;
/// Work under way (a download), in the accent colour: its text says what ("Downloading"), the colour that it is still going. Failed
/// takes precedence over it, and it over positive.
@property(nonatomic) BOOL busy;
/// An empty pill, neither positive, failed nor busy, as wide as its text and ends, never squeezed.
+ (instancetype)pill;
@end

/// A function an account's service does in ADIF Lint (Upload, Download, Confirmations…), as a pill with its symbol, its title and
/// its state's symbol after the title: neutral when it is ready, green when it is in use (Look up's account), orange when something
/// it needs is missing, faint and outlined when the account is off. VoiceOver says its title and its state in words. Its tooltip
/// (the caller's) says where ADIF Lint does it, and what is missing; VoiceOver reads it as its help.
@interface ADIFCapabilityPill : NSView
/// Its title, as given (translated by the caller), and its SF Symbol's name.
@property(nonatomic, copy) NSString *title, *symbol;
/// Its state: its colour, its state's symbol and what VoiceOver says of it.
@property(nonatomic) ADIFCapabilityState state;
/// Its state's symbol in its colour, as drawn after its title.
@property(nonatomic, readonly) NSImage *stateGlyph;
/// The function it stands for (adif::integrations::Capability), for its owner to find it by.
@property(nonatomic) uint32_t capability;
/// A pill showing `title` (as given) and `symbol`, in the Ready state.
+ (instancetype)pillWithTitle:(NSString *)title symbol:(NSString *)symbol;
@end

/// The i beside a card's explanation: its details (credits, licence, sources, instructions) show when the pointer rests on it,
/// and stay open when it is clicked, until clicked again. VoiceOver names it by what it explains ("More information about Record
/// spots"), and its help is the details.
@interface ADIFInfoButton : NSButton <NSPopoverDelegate>
/// What its popover shows (infoWithDetails: translates it; set here, it is shown as given).
@property(nonatomic, copy) NSString *details;
/// What it explains, by name (translated); nil: not named yet.
@property(nonatomic, copy) NSString *about;
/// Or the label naming it, read as it is then (a card's title, set later); it takes precedence over `about` when it has text.
@property(nonatomic, weak) NSTextField *aboutLabel;
/// An info button 18 points square showing `details`, translated.
+ (instancetype)infoWithDetails:(NSString *)details;
@end

/// A status line: hidden while it has nothing to say, so an empty one leaves no gap in its card.
@interface ADIFStatusLine : NSTextField
@end
