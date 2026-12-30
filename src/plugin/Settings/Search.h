// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// Settings' search: what each page shows, as its search table says it (the page table's pages, each its entries in the order it
// shows them), found without building a page; and the results, each a setting's title and its place ("Page › Group").
//
// Identifiers: each entry names its control and its group by their view identifiers (settings.…), which the page gives them.
// See:         docs/design/ADIF-Lint-Settings-Redesign-Plan.md, 4.4 (R14 to R17).
#pragma once

#import <Cocoa/Cocoa.h>

#include "adif_settings.h"

#include <string>
#include <vector>

namespace settingssearch {

/// A row of a page's search table: what the page shows, in the order it shows it.
struct Entry {
    NSString *group;    ///< its group's identifier (settings.…), a heading's own; nil for a page's own (its foot's Reset)
    NSString *control;  ///< the control it is, or that its label names (nil: the group's heading); "card/control" for one in a card
    NSString *title;    ///< what it is called, English (N()): a label, a heading, a button's or a switch's name; translated when searched
    NSString *keywords = nil;                     ///< more words it is found by, English (N()), translated; nil none
    const adif::settings::Spec *setting = nullptr;  ///< the declaration it edits, nil when not one
    bool translated = true;  ///< false: a name from data (an account's, a profile's, a source's), searched as it is
    NSString *hint = nil;    ///< a field's placeholder, English (N()), which the page shows in it; found as the field
    NSString *(^shown)(void) = nil;  ///< what the control shows now (a field's text, a popup's choice), found as the control; nil none
    NSString *within = nil;  ///< the card it is in, by the name the card shows (an account's): its place names that, not its group
};

/// A page's entries, in the order it shows them: its static table's rows (`table`), and where it shows items made from data (its
/// accounts, profiles, sources), theirs in place.
using Entries = std::vector<Entry>;

/// What a search found: the page, the entry (its control and group), and what the list shows of it.
struct Result {
    NSString *page;     ///< the page table's key
    NSString *control;  ///< the control to show and focus (a heading's: its group)
    NSString *title;    ///< its title, in the language shown
    NSString *place;    ///< "Page › Group", in the language shown ("Page" for a page's own)
};

/// Every match of `query` (case- and diacritic-insensitive, in the language shown): first each page's entries, in the sidebar's
/// order and each page's own, matched by title, keywords, placeholder or what the control shows; then the pages matched by their
/// titles, the lines under them or a title they were shown with (settingspage::aliases, at the group their settings are in). The first
/// is what Return takes. No page is built.
std::vector<Result> find(NSString *query);

/// The title an entry of `table` gives the control (or, `control` nil, the group's heading) with that identifier, English: what the
/// page labels it with, so that each label's text is written once, in its page's table.
NSString *title(const Entries &table, NSString *group, NSString *control);
/// The same, in the language shown: a row's label, a button's or a switch's name.
NSString *label(const Entries &table, NSString *group, NSString *control);
/// A field's placeholder from its entry, in the language shown.
NSString *hint(const Entries &table, NSString *group, NSString *control);

/// The page (its key in the page table) whose search table has the group or control with that identifier, so that a deep link
/// finds its page with no page made; nil: none has it.
NSString *pageOf(NSString *ident);

}  // namespace settingssearch
