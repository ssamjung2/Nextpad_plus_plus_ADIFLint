// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// Settings' Editor page: see EditorPage.h. Its parts: the page's table for search, its one group (a switch a row, each switch's tag
// the option adifhost::setEditorOption takes: 0 to 3 the editor's, 6 the Record Panel), and the setters the shell calls.
#import "Settings/Pages/EditorPage.h"
#import "Settings/SettingsInternal.h"

#import "UI/Theme.h"
#import "Foundation/L10n.h"

#include "Foundation/PluginHost.h"

#import "Foundation/Strings.h"

using namespace settingsinternal;

namespace {

// What the page shows, in its order: each group's heading, then its rows (Search.h); the page builds its labels from it.
const settingssearch::Entries &entries() {
    static const settingssearch::Entries table = {
        {@"settings.editor", nil, N(@"Editing")},
        {@"settings.editor", @"settings.editor.validate", N(@"Check .adi files while typing (problem marks)"), nil, &settings::autoValidate.spec},
        {@"settings.editor", @"settings.editor.colour", N(@"Colour ADIF syntax"), nil, &settings::colour.spec},
        {@"settings.editor", @"settings.editor.autocomplete", N(@"Autocomplete field names and values, with lengths"), nil,
         &settings::autocomplete.spec},
        {@"settings.editor", @"settings.editor.characters", N(@"Count lengths in characters, not bytes (for UTF-8 logs)"), nil,
         &settings::countCharacters.spec},
        {@"settings.editor", @"settings.recordpanel.switch", N(@"Record Panel: the record at the caret as a table beside the editor"), nil,
         &settings::recordPanel.spec},
    };
    return table;
}
NSString *label(NSString *group, NSString *control) { return settingssearch::label(entries(), group, control); }
NSString *groupTitle(NSString *group) { return settingssearch::title(entries(), group, nil); }  // English: sectionGroup translates

}  // namespace

@implementation ADIFEditorPage {
    NSArray<NSSwitch *> *_editorBoxes;
    NSSwitch *_recordPanel;  // the Record Panel's
}

- (NSArray<NSView *> *)sections {
    NSStackView *editing = [self editorSection];
    [self registerGroup:editing];
    return @[ editing ];
}

- (NSStackView *)editorSection {
    NSArray<NSString *> *idents =
        @[ @"settings.editor.validate", @"settings.editor.colour", @"settings.editor.autocomplete", @"settings.editor.characters" ];
    NSMutableArray<NSView *> *rows = [NSMutableArray array];
    NSMutableArray<NSSwitch *> *switches = [NSMutableArray array];
    for (NSUInteger i = 0; i < idents.count; ++i) {
        NSSwitch *s = [self toggleWithAction:@selector(editorOption:)];
        s.tag = (NSInteger)i;
        s.identifier = idents[i];
        [switches addObject:s];
        [rows addObject:settingRow(label(@"settings.editor", idents[i]), nil, nil, @[ s ])];
    }
    _editorBoxes = switches;
    _recordPanel = [self toggleWithAction:@selector(editorOption:)];
    _recordPanel.tag = 6;
    _recordPanel.identifier = @"settings.recordpanel.switch";
    [rows addObject:settingRow(label(@"settings.editor", @"settings.recordpanel.switch"), nil, nil, @[ _recordPanel ])];
    // Each a row of the Settings plan's section 5, a hairline between them; each name says what its switch does, so none has a note.
    return sectionGroup(groupTitle(@"settings.editor"), @"pencil", withRules(rows), @"settings.editor", YES, nil);
}

- (void)editorOption:(NSSwitch *)sender {
    adifhost::setEditorOption(sender.tag, sender.state == NSControlStateValueOn);
    [self summarize];
}

- (void)setRecordPanel:(BOOL)on {
    _recordPanel.state = on ? NSControlStateValueOn : NSControlStateValueOff;
}

- (void)setEditorValidate:(BOOL)validate colour:(BOOL)colour autocomplete:(BOOL)autocomplete characters:(BOOL)characters {
    BOOL on[] = {validate, colour, autocomplete, characters};
    for (NSUInteger i = 0; i < _editorBoxes.count && i < 4; ++i)
        _editorBoxes[i].state = on[i] ? NSControlStateValueOn : NSControlStateValueOff;
    [self summarize];
}

// What its group's heading says (Settings' summarize).
- (void)summarizeGroups {
    auto say = ^(NSString *ident, NSString *text) { [self say:text ofGroup:ident]; };
    NSInteger on = 0;
    for (NSSwitch *b in _editorBoxes) on += b.state == NSControlStateValueOn;
    say(@"settings.editor", TF(@"{on} of {all} on", @{@"on" : @(on), @"all" : @(_editorBoxes.count)}));
    [self markGroup:@"settings.editor" positive:on > 0];
}

+ (settingssearch::Entries)searchEntries {
    return entries();
}

@end
