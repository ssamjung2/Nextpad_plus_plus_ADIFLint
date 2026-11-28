// SPDX-License-Identifier: GPL-3.0-or-later

// Settings' search: see Search.h. Its parts: an entry's title in a table, and the search over the page table's pages' tables and
// titles, the titles pages had among them.
#import "Settings/Search.h"
#import "Settings/SettingsPage.h"

#import "Foundation/L10n.h"

namespace settingssearch {

NSString *title(const Entries &table, NSString *group, NSString *control) {
    for (const Entry &e : table)
        if ([e.group isEqualToString:group] && (control ? [e.control isEqualToString:control] : !e.control)) return e.title;
    return @"";
}

NSString *label(const Entries &table, NSString *group, NSString *control) {
    for (const Entry &e : table)
        if ([e.group isEqualToString:group] && (control ? [e.control isEqualToString:control] : !e.control))
            return e.colon ? TF(@"{label}:", @{@"label" : T(e.title)}) : T(e.title);
    return @"";
}

NSString *hint(const Entries &table, NSString *group, NSString *control) {
    for (const Entry &e : table)
        if ([e.group isEqualToString:group] && [e.control isEqualToString:control]) return T(e.hint ?: @"");
    return @"";
}

namespace {

bool has(NSString *text, NSString *query) {
    return text.length && [text rangeOfString:query options:NSCaseInsensitiveSearch | NSDiacriticInsensitiveSearch].location != NSNotFound;
}

}  // namespace

NSString *pageOf(NSString *ident) {
    if (!ident.length) return nil;
    // The groups and controls of the pages' tables, read a page at a time in the sidebar's order until one has it, and kept: a group
    // stays on its page. An identifier none has (an account set up since, say) has the tables read again.
    static NSMutableDictionary<NSString *, NSString *> *pages = [NSMutableDictionary dictionary];
    static size_t read = 0;  // the pages whose tables are in `pages`
    const std::vector<settingspage::Entry> &all = settingspage::all();
    for (int pass = 0; pass < 2; ++pass) {
        if (NSString *key = pages[ident]) return key;
        if (pass) [pages removeAllObjects], read = 0;
        for (; read < all.size(); ++read) {
            for (const Entry &e : [all[read].page searchEntries])
                for (NSString *name in @[ e.group ?: @"", e.control ?: @"" ])
                    if (name.length && !pages[name]) pages[name] = all[read].key;
            if (NSString *key = pages[ident]) return ++read, key;
        }
    }
    return nil;
}

std::vector<Result> find(NSString *query) {
    std::vector<Result> out;
    if (!query.length) return out;
    // Each page's entries, in the sidebar's order: a setting found where it is shown.
    for (const settingspage::Entry &p : settingspage::all()) {
        Entries entries = [p.page searchEntries];
        NSString *page = T(p.title);
        for (const Entry &e : entries) {
            NSString *title = !e.translated ? e.title : e.colon ? TF(@"{label}:", @{@"label" : T(e.title)}) : T(e.title);
            if (!has(title, query) && !has(e.keywords ? T(e.keywords) : nil, query) && !has(e.hint ? T(e.hint) : nil, query) &&
                !has(e.shown ? e.shown() : nil, query))
                continue;
            NSString *heading = T(settingssearch::title(entries, e.group, nil));
            NSString *place = !e.control || !heading.length ? page : TF(@"{page} › {group}", @{@"page" : page, @"group" : heading});
            if (!title.length) title = e.hint ? T(e.hint) : e.shown ? e.shown() : @"";  // a field with no label: its placeholder
            out.push_back({p.key, e.control ?: e.group, title, place});
        }
    }
    // Then a page's own title, or the line under it, or a title it had (its alias's, Settings/PageTable.mm): the page, at the group the
    // old title's settings are in now.
    for (const settingspage::Entry &p : settingspage::all()) {
        const settingspage::Alias *former = nullptr;
        for (const settingspage::Alias &a : settingspage::aliases())
            if (!former && a.title && [a.page isEqualToString:p.key] && has(T(a.title), query)) former = &a;
        if (former || has([NSString stringWithFormat:@"%@ %@", T(p.title), T(p.about)], query))
            out.push_back({p.key, former ? former->group : nil, T(p.title), T(p.title)});
    }
    return out;
}

}  // namespace settingssearch
