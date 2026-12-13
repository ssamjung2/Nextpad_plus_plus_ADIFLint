// Operating Aids' strip, the Operating Aids panel's: its rows (ADIFAidRow) and the view that shows them (ADIFAidsView).
#pragma once

#import <Cocoa/Cocoa.h>

#import "UI/Theme.h"

#include <string>
#include <vector>

// A line of Operating Aids (the operating styles' facts, suggestions and scripts; Operating Aids fill it, Panels/Qso/AidsPanel.mm).
struct ADIFAidRow {
    std::string text, why;    // the line, and why it shows (its tooltip; "" none)
    NSString *symbol = nil;   // an SF Symbol before it
    int severity = 0;         // a fact's: 0 fine, 1 note, 2 warning
    bool suggestion = false;  // a suggestion (Note, Skip, Dismiss beside it), not a fact
    bool note = false;        // it has words Note puts in NOTES for you to finish
    bool next = false;        // Chasing's next opportunity: Next beside it chooses it on the map
    bool restore = false;     // every suggestion dismissed: Bring Back beside it
    bool heading = false;     // a group's heading ("Scripts · CW", "Before")
    std::string title;        // a script: its name over its text (written out), Copy and Dismiss beside it;
                              // a {VARIABLE} left in the text has no value yet, and is marked so
};

// Operating Aids: a title (Hide or Show) over the facts, the suggestions (Note, Skip, Dismiss) and
// the scripts (Copy, Dismiss); Control-click anywhere on it for its menu. The Operating Aids panel shows
// it; Operating Aids fill it (Panels/Qso/AidsPanel.mm). Its controls are named after `prefix`: <prefix>.title, .hide, .show,
// .row.N, .name.N (a script's), .copy.N, .note.N, .skip.N, .dismiss.N, .next.N, .restore.N.
@interface ADIFAidsView : NSStackView
- (instancetype)initWithPrefix:(NSString *)prefix;
// A nil title: nothing; hidden: the title alone, with Show. `menu` is the view's Control-click menu.
- (void)setTitle:(NSString *)title rows:(const std::vector<ADIFAidRow> &)rows menu:(NSMenu *)menu hidden:(BOOL)hidden;
// A row's button ("copy", "note", "skip", "dismiss", "next", "restore", with its row), or "hide" / "show" (row -1).
@property(nonatomic, copy) void (^onAid)(NSString *action, NSInteger row);
// How it looks, from its menu (set before setTitle): text size 0 small, 1 medium, 2 large (HIG's Subheadline, Body, Title 2);
// layoutStyle 0 a list (each line with its symbol, the groups under their headings), 1 cards (each
// line on a card of its own, its fill and border faint in the tint; the headings between them), 2 a
// status display (a dark block lit in displayColours, as the Clocks are, round the whole list: the
// same in light and dark); font 0 the system's, 1 rounded, 2 monospaced, 3 serif; a tint for the
// symbols, headings, scripts' names and the cards (nil: plain grey). Each line's links are at the
// trailing end of its first line, in every layout; in cards and the status display a script's are on
// its name's line, its words under both. (Not `layout`: a property of that name replaces NSView's
// -layout, and the rows are never placed.)
@property(nonatomic) NSInteger textSize, layoutStyle, fontFamily;
@property(nonatomic, strong) NSColor *tint;
@property(nonatomic) theme::StatusDisplayColours displayColours;
@end
