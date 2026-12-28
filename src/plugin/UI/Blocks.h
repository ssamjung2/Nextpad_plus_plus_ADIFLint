// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// Blocks over one another on a page as wide as its panel (the Logbook's Summary and Awards): each block drawn in one pass that also
// measures it and says where its marks are, so the drawing, the tooltips, the clicks and what VoiceOver reads can't differ. A
// block is a VoiceOver group with an element for each mark: a button where a click does something, text elsewhere.
#pragma once

#import <Cocoa/Cocoa.h>

#include <functional>
#include <string>
#include <vector>

namespace blocks {

/// A part of a block with something to read (its tooltip, VoiceOver's words) or to click.
struct Mark {
    NSRect rect;
    std::string said;       ///< "20m: 120 QSOs (25%)"
    std::string name;       ///< what it stands for, for the block (a band's name)
    int does = 0;           ///< what a click does, the block's own numbers; 0 nothing
    bool selected = false;  ///< the one chosen
};

/// Draws, or only measures: every call gives the same sizes either way.
struct Pen {
    bool draw = false, dark = false;
    CGFloat width = 0;
    /// One line from `x` on (`align` -1) or up to it (1), cut with "…" at `most` points; its width.
    CGFloat text(const std::string &str, CGFloat x, CGFloat y, NSFont *font, NSColor *colour, int align, CGFloat most) const;
    /// Lines broken at `wide` points; their height.
    CGFloat wrapped(const std::string &str, CGFloat x, CGFloat y, NSFont *font, NSColor *colour, CGFloat wide) const;
    void hairline(CGFloat y) const;
    /// A bar `high` points high, square at its start, 4-point corners at its end.
    void bar(CGFloat x, CGFloat y, CGFloat wide, CGFloat high, NSColor *colour) const;
    /// A column up from `base`, square there, rounded at its top.
    void column(CGFloat x, CGFloat base, CGFloat wide, CGFloat high, NSColor *colour) const;
};
/// A text's width in a font.
CGFloat widthOf(const std::string &str, NSFont *font);

}  // namespace blocks

/// A block. A kind of block overrides paint: and what follows it.
@interface ADIFBlock : NSView
/// Draws it with `pen`, from its top, and adds its marks (mark:); its height.
- (CGFloat)paint:(const blocks::Pen &)pen;
- (void)mark:(const blocks::Mark &)mark;
/// The mark at a point of the block; nullptr where there is none.
- (const blocks::Mark *)markAt:(NSPoint)point;
/// A click on a mark that does something, or VoiceOver's press.
- (void)does:(const blocks::Mark &)mark;
/// Its right-click menu; `at` the mark clicked, nullptr none.
- (NSMenu *)menuAt:(const blocks::Mark *)at;
/// Its name for VoiceOver.
- (NSString *)title;
@end

/// The page: its blocks from the top, each as high as it needs at the page's width, then a line of help. Its height is its own.
@interface ADIFBlocksPage : NSView
/// The line of help under the blocks, as given; set before the blocks.
@property(nonatomic, copy) NSString *hint;
/// The right-click menu away from the blocks.
@property(nonatomic, copy) NSMenu * (^pageMenu)(void);
/// The blocks, in place of those it had.
- (void)setBlocks:(NSArray<ADIFBlock *> *)blocks;
@end
