// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// Edit Scripts: see Scripts.h. Its parts: how a script's activities and modes read in the list, and the window (its list, its
// fields, the preview and its buttons).
#import "Tools/Scripts.h"

#import "Services/AidScripts.h"
#import "Foundation/L10n.h"
#import "Foundation/PluginHost.h"
#import "Foundation/Strings.h"
#import "Tools/TaskWindow.h"
#import "UI/Controls.h"
#import "Foundation/Observe.h"
#include "adif_aids.h"

using namespace adifhost;
namespace sc = adif::scripts;

namespace scriptsui {

using aidscripts::all, aidscripts::save, aidscripts::textOf, aidscripts::titleOf;  // the scripts file (Services/AidScripts)

namespace {

#pragma mark - How a script reads in the list

namespace aids = adif::aids;

// The ticks, in their order, and the bits each stands for: Activating's are an activation's and a contest's.
const aids::Activity kActivities[] = {aids::Activity::Everyday, aids::Activity::Hunting, aids::Activity::Activating};
unsigned tickBits(aids::Activity a) {
    return a == aids::Activity::Everyday ? aids::kEveryday : a == aids::Activity::Hunting ? aids::kHunting : aids::kActivating;
}

std::string activitiesText(unsigned activities) {
    std::string out;
    for (aids::Activity a : kActivities)
        if (activities & tickBits(a)) out += (out.empty() ? "" : ", ") + tr(aids::activityTitle(a));
    return out.empty() ? tr("none") : out;
}

std::string modesText(unsigned modes) {
    std::string out;
    for (int i = 0; i < sc::kModeGroupCount; ++i)
        if (modes & sc::modeBit((sc::ModeGroup)i)) out += (out.empty() ? "" : ", ") + tr(sc::modeGroupTitle((sc::ModeGroup)i));
    return out.empty() ? tr("none") : out;
}

#pragma mark - The window

struct {
    ADIFTaskWindow *w = nil;
    std::vector<sc::Script> list;  // the table's rows
    NSTextField *name = nil, *text = nil;
    NSPopUpButton *when = nil, *insert = nil;
    NSMutableArray<NSButton *> *activities = nil, *modes = nil;
} ed;

sc::Script *chosen() {
    std::vector<NSInteger> sel = [ed.w.pane.table selectedRows];
    return sel.size() == 1 && (size_t)sel[0] < ed.list.size() ? &ed.list[(size_t)sel[0]] : nullptr;
}

std::vector<std::string> rowOf(const sc::Script &s) {
    return {titleOf(s) + (s.changed ? " " + tr("(changed)") : !s.builtIn ? " " + tr("(yours)") : ""), activitiesText(s.activities),
            modesText(s.modes), s.before ? tr("Before a contact") : tr("During a contact"), textOf(s)};
}

void showList(const std::string &select) {
    std::vector<std::vector<std::string>> rows;
    std::vector<std::string> keys;
    std::vector<bool> ticks;
    for (const sc::Script &s : ed.list) {
        rows.push_back(rowOf(s));
        keys.push_back(s.id);
        ticks.push_back(s.shown);
    }
    [ed.w.pane.table setRows:rows severities:std::vector<int>() keys:keys ticks:ticks keepTicks:NO];
    for (size_t i = 0; i < ed.list.size(); ++i)
        if (!select.empty() && ed.list[i].id == select) [ed.w.pane.table selectRow:(NSInteger)i];
}

// What the chosen script says now, written out with New QSO's and the station's values.
void preview(NSString *typed) {
    sc::Script *s = chosen();
    if (!s) {
        [ed.w.pane setStatus:T(@"Choose a script to change it, or New Script for one of your own. Tick a script to show it in “Elmer” "
                               @"Operating Aids.")
                    severity:-1];
        return;
    }
    std::vector<std::string> missing;
    std::string written = sc::fill(typed ? ADIFStd(typed) : textOf(*s), scriptValues(), &missing);
    std::string list;
    for (const std::string &m : missing) list += (list.empty() ? "{" : ", {") + m + "}";
    std::string said = trf("Now: {text}", {{"text", written}});
    if (!missing.empty())
        said += "  ·  " + trf("Not known yet: {variables} (New QSO, or the profile's Station Facts)", {{"variables", list}});
    [ed.w.pane setStatus:ADIFString(said) severity:missing.empty() ? -1 : 1];
}

void fillFields() {
    sc::Script *s = chosen();
    BOOL on = s != nullptr;
    for (NSControl *c : @[ ed.name, ed.text, ed.when, ed.insert ]) c.enabled = on;
    for (NSButton *b in ed.activities) b.enabled = on;
    for (NSButton *b in ed.modes) b.enabled = on;
    ed.name.stringValue = s ? ADIFString(titleOf(*s)) : @"";
    ed.text.stringValue = s ? ADIFString(textOf(*s)) : @"";
    [ed.when selectItemAtIndex:s && s->before ? 1 : 0];
    for (size_t i = 0; i < std::size(kActivities); ++i)
        ed.activities[i].state = s && (s->activities & tickBits(kActivities[i])) ? NSControlStateValueOn : NSControlStateValueOff;
    for (NSUInteger i = 0; i < ed.modes.count; ++i)
        ed.modes[i].state = s && (s->modes & sc::modeBit((sc::ModeGroup)i)) ? NSControlStateValueOn : NSControlStateValueOff;
    preview(nil);
}

// The chosen script as the fields have it now: kept, and its row with it.
void apply() {
    sc::Script *s = chosen();
    if (!s) return;
    std::string name = ADIFStd(ed.name.stringValue), text = ADIFStd(ed.text.stringValue);
    if (name != titleOf(*s)) s->title = name.empty() ? s->title : name;
    if (text != textOf(*s)) s->text = text;
    s->before = ed.when.indexOfSelectedItem == 1;
    // Activating, still ticked, keeps what it was for (a built-in's for a contest alone); ticked afresh, both.
    unsigned activities = 0, modes = 0;
    for (size_t i = 0; i < std::size(kActivities); ++i) {
        if (ed.activities[i].state != NSControlStateValueOn) continue;
        const unsigned bits = tickBits(kActivities[i]);
        activities |= (bits == aids::kActivating && (s->activities & bits)) ? s->activities & bits : bits;
    }
    for (NSUInteger i = 0; i < ed.modes.count; ++i)
        if (ed.modes[i].state == NSControlStateValueOn) modes |= sc::modeBit((sc::ModeGroup)i);
    s->activities = activities, s->modes = modes;
    if (const sc::Script *b = sc::findBuiltIn(s->id))
        s->changed = s->title != b->title || s->text != b->text || s->activities != b->activities || s->modes != b->modes ||
                     s->before != b->before;
    std::string id = s->id;
    save(ed.list);
    ed.list = all();
    showList(id);
    preview(nil);
}

void make() {
    ADIFTaskWindow *w = [[ADIFTaskWindow alloc] initWithTitle:@"Scripts" identifier:@"scripts.window" size:NSMakeSize(1000, 560) headline:NO];
    ed.w = w;
    [w.pane setTarget:T(@"Operating Aids' scripts: what to say or send, written out with your station's facts and the contact's")];
    ed.name = ADIFTextField(T(@"Its name"), 220);
    ed.name.identifier = @"scripts.name";
    ed.when = ADIFPopup(@[ T(@"During a contact"), T(@"Before a contact (calling CQ)") ]);
    ed.when.identifier = @"scripts.when";
    [w.pane addOptionRow:@[ ADIFLabel(T(@"Name:")), ed.name, ADIFLabel(T(@"When:")), ed.when ]];
    ed.activities = [NSMutableArray array];
    NSMutableArray<NSView *> *activityRow = [NSMutableArray arrayWithObject:ADIFLabel(T(@"For:"))];
    for (aids::Activity a : kActivities) {
        NSButton *b = ADIFCheckbox(ADIFString(tr(aids::activityTitle(a))), NO);
        b.identifier = [@"scripts.activity." stringByAppendingString:ADIFString(std::string(aids::activityId(a)))];
        if (a == aids::Activity::Activating) b.toolTip = T(@"While an activation runs, or a contest");
        ADIFOnAction(b, ^{ apply(); });
        [ed.activities addObject:b];
        [activityRow addObject:b];
    }
    [w.pane addOptionRow:activityRow];
    ed.modes = [NSMutableArray array];
    NSMutableArray<NSView *> *modeRow = [NSMutableArray arrayWithObject:ADIFLabel(T(@"Modes:"))];
    for (int i = 0; i < sc::kModeGroupCount; ++i) {
        NSButton *b = ADIFCheckbox(ADIFString(tr(sc::modeGroupTitle((sc::ModeGroup)i))), NO);
        b.identifier = [@"scripts.mode." stringByAppendingString:ADIFString(std::string(sc::modeGroupId((sc::ModeGroup)i)))];
        ADIFOnAction(b, ^{ apply(); });
        [ed.modes addObject:b];
        [modeRow addObject:b];
    }
    [w.pane addOptionRow:modeRow];
    ed.text = ADIFTextField(T(@"What to say or send: {CALL} DE {MYCALL}…"), 600);
    ed.text.identifier = @"scripts.text";
    ed.text.cell.wraps = YES;
    ed.text.cell.scrollable = NO;
    ed.text.lineBreakMode = NSLineBreakByWordWrapping;
    [ed.text.heightAnchor constraintEqualToConstant:44].active = YES;
    ed.insert = [[NSPopUpButton alloc] initWithFrame:NSZeroRect pullsDown:YES];
    ed.insert.identifier = @"scripts.insert";
    [ed.insert addItemWithTitle:T(@"Insert Variable")];
    ed.insert.menu.autoenablesItems = NO;
    for (const sc::Variable &v : sc::variables()) {
        NSString *token = [NSString stringWithFormat:@"{%s}", v.name];
        NSMenuItem *mi = [ed.insert.menu addItemWithTitle:[NSString stringWithFormat:@"%@  %@", token, T(ADIFString(v.what))]
                                                   action:nil keyEquivalent:@""];
        ADIFBlockMenuItem(mi, ^{
            // At the caret while it is being typed in, else at its end.
            NSText *editor = ed.text.currentEditor;
            if (editor) {
                [editor insertText:token];
                ed.text.stringValue = editor.string;
            } else {
                ed.text.stringValue = [ed.text.stringValue stringByAppendingString:token];
            }
            apply();
        });
    }
    [w.pane addOptionRow:@[ ADIFLabel(T(@"Script:")), ed.text, ed.insert ]];
    for (NSControl *c : @[ ed.name, ed.text ]) {
        ((NSTextField *)c).cell.sendsActionOnEndEditing = YES;
        ADIFOnAction(c, ^{ apply(); });
    }
    ADIFOnAction(ed.when, ^{ apply(); });
    ui::observe(NSControlTextDidChangeNotification, ed.text, nil, ^(NSNotification *) { preview(ed.text.stringValue); });
    [w.pane.table setColumns:std::vector<ADIFRecordsColumn>{{"title", "Script", 220}, {"activities", "For", 150}, {"modes", "Modes", 150},
                                                            {"when", "When", 120}, {"text", "Text", 420}}
        checkboxes:YES
          sortable:NO];
    w.pane.table.onSelectionChanged = ^{ fillFields(); };
    w.pane.table.onTicksChanged = ^{
        std::vector<bool> ticks = [ed.w.pane.table ticked];
        for (size_t i = 0; i < ed.list.size() && i < ticks.size(); ++i) ed.list[i].shown = ticks[i];
        save(ed.list);
    };
    [w.pane addButton:@"New Script" trailing:NO action:^{
        sc::Script s;
        s.id = sc::newId(ed.list);
        s.title = tr("New script");
        s.activities = aids::kEveryday | aids::kActivating;
        s.modes = sc::kAllModes;
        s.text = "{CALL} DE {MYCALL} ";
        ed.list.push_back(s);
        save(ed.list);
        ed.list = all();
        showList(s.id);
        fillFields();
        [ed.w.window makeFirstResponder:ed.name];
    }];
    [w.pane addButton:@"Duplicate" trailing:NO action:^{
        sc::Script *s = chosen();
        if (!s) return [ed.w.pane setStatus:T(@"Choose the script to copy.") severity:1];
        sc::Script copy = *s;
        copy.id = sc::newId(ed.list);
        copy.title = titleOf(*s) + " " + tr("copy");
        copy.text = textOf(*s);
        copy.builtIn = copy.changed = copy.words = false;
        ed.list.push_back(copy);
        save(ed.list);
        ed.list = all();
        showList(copy.id);
        fillFields();
    }];
    [w.pane addButton:@"Remove" trailing:NO action:^{
        std::vector<NSInteger> sel = [ed.w.pane.table selectedRows];
        if (sel.empty()) return [ed.w.pane setStatus:T(@"Choose the scripts to remove.") severity:1];
        std::sort(sel.rbegin(), sel.rend());
        bool builtIn = false;
        for (NSInteger r : sel)
            if ((size_t)r < ed.list.size()) {
                builtIn |= ed.list[(size_t)r].builtIn;
                ed.list.erase(ed.list.begin() + r);
            }
        save(ed.list);
        ed.list = all();
        showList("");
        fillFields();
        std::string said = trp("Removed {n} script.", "Removed {n} scripts.", (long long)sel.size());
        if (builtIn) said += " " + tr("Restore Built-in Scripts brings back the built-in ones.");
        [ed.w.pane setStatus:ADIFString(said) severity:-1];
    }];
    [w.pane addButton:@"Restore Built-in Scripts" trailing:NO action:^{
        NSAlert *alert = [[NSAlert alloc] init];
        alert.messageText = T(@"Restore the built-in scripts?");
        alert.informativeText = T(@"Each built-in script comes back as it was, shown in “Elmer” Operating Aids; your changes to them are lost. "
                                  @"Your own scripts stay.");
        [alert addButtonWithTitle:T(@"Restore")];
        [alert addButtonWithTitle:T(@"Cancel")];
        // HIG Alerts: "Use the destructive style to identify a button that performs a destructive action people didn't deliberately
        // choose" (your changes to the built-in scripts are lost); NSButton's hasDestructiveAction, macOS 11. Escape for Cancel in every
        // language: NSAlert gives Escape to "any button with a title of 'Cancel'" (addButtonWithTitle:), not to its translations.
        alert.buttons[0].hasDestructiveAction = YES;
        alert.buttons[1].keyEquivalent = @"\e";
        [alert beginSheetModalForWindow:ed.w.window
                      completionHandler:^(NSModalResponse r) {
                          if (r != NSAlertFirstButtonReturn) return;
                          std::vector<sc::Script> list = sc::builtIns();
                          for (const sc::Script &s : ed.list)
                              if (!s.builtIn) list.push_back(s);
                          ed.list = list;
                          save(ed.list);
                          ed.list = all();
                          showList("");
                          fillFields();
                      }];
    }];
}

}  // namespace

void shownChanged() {
    if (ed.w && ed.w.window.visible) {
        ed.list = all();
        showList("");
    }
}

void cmdEditScripts(const std::string &id) {
    if (!ed.w) make();
    ed.list = all();
    showList(id.empty() && !ed.list.empty() ? ed.list.front().id : id);
    fillFields();
    [ed.w show];
}

}  // namespace scriptsui
