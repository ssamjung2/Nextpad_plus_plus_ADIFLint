// Settings' Editor page: editing, ADX files and the ADIF version the checks follow.
#import "Settings/Pages/EditorPage.h"
#import "Settings/SettingsInternal.h"

#import "UI/Theme.h"
#import "Foundation/L10n.h"

#import "Services/SpecUpdate.h"

#include "Foundation/PluginHost.h"
#include "adif_spec.h"

#import "Foundation/Strings.h"
#import "Foundation/Observe.h"

using namespace settingsinternal;

namespace {

// What the page shows, in its order: each group's heading, then its rows (Search.h); the page builds its labels from it.
const settingssearch::Entries &entries() {
    static const settingssearch::Entries table = {
        {@"settings.editor", nil, N(@"Editing")},
        {@"settings.editor", @"settings.editor.validate", N(@"Check .adi files while typing (problem marks)"), nil, &settings::autoValidate.spec},
        {@"settings.editor", @"settings.editor.colour", N(@"Colour ADIF syntax"), nil, &settings::colour.spec},
        {@"settings.editor", @"settings.editor.autocomplete", N(@"Autocomplete field names and values, with lengths"), nil, &settings::autocomplete.spec},
        {@"settings.editor", @"settings.editor.characters", N(@"Count lengths in characters, not bytes (for UTF-8 logs)"), nil,
         &settings::countCharacters.spec},
        {@"settings.editor", @"settings.checkonopen.switch", N(@"Check the log when a file opens"), nil, &settings::checkLogOnOpen.spec},
        {@"settings.editor", @"settings.recordpanel.switch", N(@"Record Panel: the record at the caret as a table beside the editor"), nil,
         &settings::recordPanel.spec},
        {@"settings.adx", nil, N(@"ADX Files")},
        {@"settings.adx", @"settings.adx.switch", N(@"Check ADX files"), nil, &settings::checkAdx.spec},
        {@"settings.adifversion", nil, N(@"ADIF Version")},
        {@"settings.adifversion", @"settings.adifversion.popup", N(@"Check against:"), nil, &settings::adifVersion.spec, true, nil,
         ^NSString * {
             for (const auto &[value, title] : adifhost::adifVersionChoices())
                 if (value == settings::adifVersion.get()) return @(title.c_str());
             return adifhost::adifVersionChoices().empty() ? @"" : @(adifhost::adifVersionChoices().front().second.c_str());
         }},
        {@"settings.adifversion", @"settings.adifversion.weekly", N(@"Look for new ADIF versions each week (adif.org.uk)"), nil,
         &settings::adifCheckWeekly.spec},
        {@"settings.adifversion", @"settings.adifversion.check", N(@"Check Now")},
    };
    return table;
}
NSString *label(NSString *group, NSString *control) { return settingssearch::label(entries(), group, control); }
NSString *groupTitle(NSString *group) { return settingssearch::title(entries(), group, nil); }  // English: sectionGroup translates

}  // namespace

@implementation ADIFEditorPage {
    NSSwitch *_checkOnOpen;
    NSArray<NSSwitch *> *_editorBoxes;
    NSSwitch *_adxSwitch;
    NSStackView *_adxGroup;
    NSPopUpButton *_adifVersion;
    NSSwitch *_recordPanel;  // the Record Panel's
    NSTextField *_adifUpdate;  // ADIF Version: what is known of newer versions
    NSButton *_adifWeekly, *_adifCheck;
    id _adifUpdateObserver;
    NSStackView *_adifVersionGroup;  // the ADIF version card
}

- (NSArray<NSView *> *)sections {
    NSStackView *editing = [self editorSection];
    for (NSStackView *group in @[ editing, _adifVersionGroup, _adxGroup ]) [self registerGroup:group];
    return @[ editing, _adxGroup, _adifVersionGroup ];
}

- (NSStackView *)editorSection {
    NSArray<NSString *> *idents = @[ @"settings.editor.validate", @"settings.editor.colour", @"settings.editor.autocomplete", @"settings.editor.characters" ];
    NSMutableArray<NSView *> *rows = [NSMutableArray array];
    NSMutableArray<NSSwitch *> *switches = [NSMutableArray array];
    for (NSUInteger i = 0; i < idents.count; ++i) {
        NSSwitch *s = [self toggleWithAction:@selector(editorOption:)];
        s.tag = (NSInteger)i;
        s.identifier = idents[i];
        [switches addObject:s];
        [rows addObject:toggleRow(label(@"settings.editor", idents[i]), s)];
    }
    _editorBoxes = switches;
    // The ADIF version the checks follow: the newest (which moves on as ADIF Lint learns newer ones), or a fixed older one.
    _adifVersion = [[NSPopUpButton alloc] initWithFrame:NSZeroRect pullsDown:NO];
    _adifVersion.identifier = @"settings.adifversion.popup";
    for (const auto &[value, title] : adifhost::adifVersionChoices()) {
        [_adifVersion addItemWithTitle:ADIFString(title)];
        _adifVersion.lastItem.representedObject = ADIFString(value);
    }
    _adifVersion.target = self;
    _adifVersion.action = @selector(adifVersionChosen:);
    NSTextField *help = wrapping(@"The ADIF version the problem marks, Check Log and autocomplete follow, and the one the logs ADIF Lint "
                                 @"writes declare. Choose an older one when your logs must suit a program that reads it: fields and "
                                 @"values that came later are marked, with the version that brought them. The version each log "
                                 @"declares checks every log against its own ADIF_VER. Check Log offers the same choice.",
                                 NSFont.smallSystemFontSize, theme::faint());
    // Newer versions: adif.org.uk looked at each week (or now); one published is read into the checks (SpecUpdate.h).
    _adifUpdate = wrapping(@"", NSFont.smallSystemFontSize, theme::faint());
    _adifUpdate.identifier = @"settings.adifversion.update";
    _adifWeekly = [NSButton checkboxWithTitle:label(@"settings.adifversion", @"settings.adifversion.weekly") target:self action:@selector(adifWeeklyChanged:)];
    _adifWeekly.identifier = @"settings.adifversion.weekly";
    _adifWeekly.toolTip = T(@"Reads adif.org.uk's latest release number once a week; a new version's files are downloaded, read into the checks "
                            @"and tried on its own test QSOs. Not offline or on a slow connection.");
    _adifCheck = [NSButton buttonWithTitle:label(@"settings.adifversion", @"settings.adifversion.check") target:self action:@selector(adifCheckNow:)];
    _adifCheck.identifier = @"settings.adifversion.check";
    NSStackView *updateRow = [NSStackView stackViewWithViews:@[ _adifWeekly, _adifCheck ]];
    updateRow.spacing = 12;
    if (!_adifUpdateObserver) {
        __weak ADIFEditorPage *weakSelf = self;
        _adifUpdateObserver = ui::observeOnMain(ADIFSpecUpdateChangedNotification, nil, self, ^(NSNotification *) { [weakSelf fillAdifUpdate]; });
    }
    _adifVersionGroup = sectionGroup(groupTitle(@"settings.adifversion"), @"doc.text",
                                     @[ field(label(@"settings.adifversion", @"settings.adifversion.popup"), _adifVersion), help, updateRow, _adifUpdate ],
                                     @"settings.adifversion", YES, nil);
    [self fillAdifUpdate];
    _adxSwitch = [self toggleWithAction:@selector(editorOption:)];
    _adxSwitch.tag = 4;
    _adxSwitch.identifier = @"settings.adx.switch";
    _adxGroup = sectionGroup(groupTitle(@"settings.adx"), @"doc.richtext",
                             @[ explained(@"ADX is ADIF's XML form. With this on, .adx and other XML files are checked against the ADX schemas.",
                                          @"ADX is defined by the ADIF specification (adif.org). Off, XML files are not checked and their problem marks are removed."),
                                toggleRow(label(@"settings.adx", @"settings.adx.switch"), _adxSwitch) ],
                             @"settings.adx", YES, nil);
    _checkOnOpen = [self toggleWithAction:@selector(editorOption:)];
    _checkOnOpen.tag = 5;
    _checkOnOpen.identifier = @"settings.checkonopen.switch";
    [rows addObject:toggleRow(label(@"settings.editor", @"settings.checkonopen.switch"), _checkOnOpen)];
    _recordPanel = [self toggleWithAction:@selector(editorOption:)];
    _recordPanel.tag = 6;
    _recordPanel.identifier = @"settings.recordpanel.switch";
    [rows addObject:toggleRow(label(@"settings.editor", @"settings.recordpanel.switch"), _recordPanel)];
    return sectionGroup(groupTitle(@"settings.editor"), @"pencil", rows, @"settings.editor", YES, nil);
}

- (void)adifVersionChosen:(id)sender {
    adifhost::chooseAdifVersion(ADIFStd(_adifVersion.selectedItem.representedObject ?: @""));
    [self summarize];
}

- (void)refreshAdifVersions {
    NSString *chosen = _adifVersion.selectedItem.representedObject ?: @"";
    [_adifVersion removeAllItems];
    for (const auto &[value, title] : adifhost::adifVersionChoices()) {
        [_adifVersion addItemWithTitle:ADIFString(title)];
        _adifVersion.lastItem.representedObject = ADIFString(value);
    }
    NSInteger at = [_adifVersion indexOfItemWithRepresentedObject:chosen];
    [_adifVersion selectItemAtIndex:at < 0 ? 0 : at];
    [self fillAdifUpdate];
    [self summarize];
}

- (void)fillAdifUpdate {
    if (!_adifUpdate) return;
    _adifUpdate.stringValue = adifupdates::checking() ? T(@"Looking at adif.org.uk...") : ADIFString(adifupdates::status());
    _adifWeekly.state = adifupdates::weekly() ? NSControlStateValueOn : NSControlStateValueOff;
    _adifCheck.enabled = !adifupdates::checking();
}

- (void)adifWeeklyChanged:(NSButton *)sender {
    adifupdates::setWeekly(sender.state == NSControlStateValueOn);
}

- (void)adifCheckNow:(id)sender {
    __weak ADIFEditorPage *weakSelf = self;
    adifupdates::checkNow(^(BOOL, NSString *message) {
        ADIFEditorPage *me = weakSelf;
        if (!me) return;
        [me fillAdifUpdate];
        if (message.length && !adifupdates::checking()) me->_adifUpdate.stringValue = message;
    });
    [self fillAdifUpdate];
}

- (void)setAdifVersion:(NSString *)version {
    NSInteger at = [_adifVersion indexOfItemWithRepresentedObject:version ?: @""];
    [_adifVersion selectItemAtIndex:at < 0 ? 0 : at];
    [self summarize];
}

- (void)editorOption:(NSSwitch *)sender {
    adifhost::setEditorOption(sender.tag, sender.state == NSControlStateValueOn);
    [self summarize];
}

- (void)setRecordPanel:(BOOL)on {
    _recordPanel.state = on ? NSControlStateValueOn : NSControlStateValueOff;
}

- (void)setCheckLogOnOpen:(BOOL)on {
    _checkOnOpen.state = on ? NSControlStateValueOn : NSControlStateValueOff;
    [self summarize];
}

- (void)setAdxCheck:(BOOL)on {
    _adxSwitch.state = on ? NSControlStateValueOn : NSControlStateValueOff;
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
    NSArray<NSSwitch *> *editing = _checkOnOpen ? [_editorBoxes arrayByAddingObject:_checkOnOpen] : _editorBoxes;
    NSInteger on = 0;
    for (NSSwitch *b in editing) on += b.state == NSControlStateValueOn;
    say(@"settings.editor", [_adifVersion.selectedItem.representedObject isEqual:@"file"]
                                ? TF(@"{on} of {all} on \u00B7 each log's ADIF_VER", @{@"on" : @(on), @"all" : @(editing.count)})
                                : TF(@"{on} of {all} on \u00B7 ADIF {version}", @{@"on" : @(on), @"all" : @(editing.count),
                                                                               @"version" : @(adif::specVersion())}));
    [self markGroup:@"settings.editor" positive:on > 0];
}

+ (settingssearch::Entries)searchEntries {
    return entries();
}

@end
