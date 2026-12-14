// Operating Aids' view, the Operating Aids panel's: blocks of lines (ADIFAidBlock), in the look its menu chose.
#pragma once

#import <Cocoa/Cocoa.h>

#import "UI/Theme.h"

#include <string>
#include <vector>

// A line of a block (Operating Aids fill them, Panels/Qso/AidsBlocks.mm).
struct ADIFAidRow {
    enum Kind {
        Fact,        // a line as it is: the style's facts, your QSOs with the call
        Banner,      // a fact in larger type, what Now leads with; with `needed`, a count and its bar
        Suggestion,  // Note, Skip and Dismiss beside it
        Restore,     // every suggestion dismissed: Bring Back beside it
        OpenStep,    // the open step: its script in an outlined box, Copy and Dismiss beside its name. A click anywhere on it copies
        Step,        // a closed one: a line whose click opens it
        Part,        // a part of Reference: a line whose click opens or closes it
        Entry,       // a line of a table: `title` (a frequency, a code) in a column of its own, then the text
        Footnote,    // where a table comes from
    } kind = Fact;
    std::string text, why;      // the line, and why it shows (its tooltip; "" none)
    std::string title;          // a step's name; an entry's first column
    NSString *symbol = nil;     // an SF Symbol before it (nil: the kind's own)
    int severity = 0;           // a fact's: 0 fine, 1 note, 2 warning
    struct Piece {
        std::string text;
        int severity = 0;
    };
    std::vector<Piece> pieces;  // several facts on one line, each in its severity's colour (`text` is them all); empty: one
    int most = 3;               // the lines it may wrap to, then cut at the end; 0: as many as it takes
    bool note = false;          // a suggestion with words Note puts in NOTES for you to finish
    bool next = false;          // Chasing's next opportunity: Next beside it chooses it on the map
    size_t count = 0, needed = 0;  // an activation's QSOs and how many it needs (0: no bar)
    size_t step = 0, steps = 0;    // which step of how many, from 1
    bool copied = false;        // a step whose script was copied
    bool typed = false;         // a script sent as characters (CW, the keyboard modes), so shown in a typewriter's
    bool open = false;          // a part's: its lines follow it
};
// A block: lines that belong together, a group to VoiceOver by its name.
struct ADIFAidBlock {
    std::string id, name;       // "now" (in its identifier) and "Now"
    std::string heading, why;   // shown over its lines, and its tooltip; "" none
    std::vector<ADIFAidRow> rows;
};
// What the view shows.
struct ADIFAidsContents {
    NSString *title = nil;      // nil: nothing at all
    bool hidden = false;        // the title alone, with Show
    NSString *waiting = nil;    // how many suggestions the panel is too short for, beside the title; nil none
    NSString *waitingWhy = nil;
    bool compact = false;       // a short panel: the lines closer together
    std::vector<ADIFAidBlock> blocks;
};

// Operating Aids: the title (Hide or Show), then the blocks; Control-click anywhere on it for its menu. Its controls are named after
// `prefix`, the lines numbered through the blocks: <prefix>.title, .waiting, .hide, .show, .block.ID, .heading.ID, .row.N (a line's words),
// .bar.N, .name.N (the open step's), .copy.N, .step.N (a closed step), .part.N, .entry.N, .note.N, .skip.N, .dismiss.N, .next.N, .restore.N.
@interface ADIFAidsView : NSStackView
- (instancetype)initWithPrefix:(NSString *)prefix;
// Drawn again only when something in it changed, so the keyboard's and VoiceOver's place in it stays; when it is, the control that had
// the keyboard has it again (or the first one like it: Copy on the step that opened after the one just copied).
- (void)show:(const ADIFAidsContents &)contents menu:(NSMenu *)menu;
// A line's button ("copy", "step", "part", "note", "skip", "dismiss", "next", "restore", with its line), or "hide" / "show" (line -1).
@property(nonatomic, copy) void (^onAid)(NSString *action, NSInteger row);
// How it looks, from its menu (set before show): text size 0 small, 1 medium, 2 large (HIG's Subheadline, Body, Title 2);
// layoutStyle 0 a list, 1 cards (each block on a card, its fill and border faint in the tint), 2 a status display (a dark block lit in
// displayColours, as the Clocks are, round them all: the same in light and dark); font 0 the system's, 1 rounded, 2 monospaced, 3
// serif (a script sent as characters is monospaced in each); a tint for the symbols, headings, scripts' names, the open step's outline
// and the cards (nil: plain grey). (Not `layout`: a property of that name replaces NSView's -layout, and the lines are never placed.)
@property(nonatomic) NSInteger textSize, layoutStyle, fontFamily;
@property(nonatomic, strong) NSColor *tint;
@property(nonatomic) theme::StatusDisplayColours displayColours;
@end
