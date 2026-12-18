// SPDX-License-Identifier: GPL-3.0-or-later

// Settings' Linting page (LintingPage.h): its search table, then the ADIF version the checks follow, ADX files, Check Log when a log
// opens and the rules' link.
#import "Settings/Pages/LintingPage.h"
#import "Settings/SettingsInternal.h"

#import "UI/Presenting.h"
#import "UI/Theme.h"
#import "Foundation/L10n.h"
#import "Foundation/Network.h"

#import "Services/SpecUpdate.h"

#include "Foundation/PluginHost.h"
#include "adif_spec.h"

#import "Foundation/Strings.h"
#import "Foundation/Observe.h"

using namespace settingsinternal;

namespace {

// The rules' list: docs/RULES.md, made from the rules' catalogue (src/core/adif_rules.cpp) and not installed with the plugin, so the
// project's page shows it, as the Map's Help shows the user guide.
NSString *const kRulesUrl = @"https://github.com/ssamjung2/Nextpad_plus_plus_ADIFLint/blob/main/docs/RULES.md";

// What the page shows, in its order: each group's heading, then its rows (Search.h); the page builds its labels from it.
const settingssearch::Entries &entries() {
    static const settingssearch::Entries table = {
        {@"settings.adifversion", nil, N(@"ADIF Version")},
        {@"settings.adifversion", @"settings.adifversion.popup", N(@"Check against"), nil, &settings::adifVersion.spec, true, nil,
         ^NSString * {
             for (const auto &[value, title] : adifhost::adifVersionChoices())
                 if (value == settings::adifVersion.get()) return @(title.c_str());
             return adifhost::adifVersionChoices().empty() ? @"" : @(adifhost::adifVersionChoices().front().second.c_str());
         }},
        {@"settings.adifversion", @"settings.adifversion.weekly", N(@"Look for new ADIF versions each week (adif.org.uk)"), nil,
         &settings::adifCheckWeekly.spec},
        {@"settings.adifversion", @"settings.adifversion.check", N(@"Check Now")},
        {@"settings.adx", nil, N(@"ADX Files")},
        {@"settings.adx", @"settings.adx.switch", N(@"Check ADX files"), nil, &settings::checkAdx.spec},
        {@"settings.checklog", nil, N(@"Check Log")},
        {@"settings.checklog", @"settings.checkonopen.switch", N(@"Check the log when a file opens"), nil, &settings::checkLogOnOpen.spec},
        {@"settings.rules", nil, N(@"Rules")},
        {@"settings.rules", @"settings.rules.link", N(@"The rules ADIF Lint checks")},
    };
    return table;
}
NSString *label(NSString *group, NSString *control) { return settingssearch::label(entries(), group, control); }
NSString *groupTitle(NSString *group) { return settingssearch::title(entries(), group, nil); }  // English: sectionGroup translates

}  // namespace

@implementation ADIFLintingPage {
    NSSwitch *_checkOnOpen;
    NSSwitch *_adxSwitch;
    NSStackView *_adxGroup;
    NSPopUpButton *_adifVersion;
    NSTextField *_adifUpdate;  // ADIF Version: what is known of newer versions
    NSSwitch *_adifWeekly;
    NSButton *_adifCheck;
    id _adifUpdateObserver;
    NSStackView *_adifVersionGroup;  // the ADIF version card
}

- (NSArray<NSView *> *)sections {
    [self adifVersionSection];
    NSStackView *checkLog = [self checkLogSection], *rules = [self rulesSection];
    for (NSStackView *group in @[ _adifVersionGroup, _adxGroup, checkLog, rules ]) [self registerGroup:group];
    return @[ _adifVersionGroup, _adxGroup, checkLog, rules ];
}

// The ADIF version card, and the ADX one.
- (void)adifVersionSection {
    // The ADIF version the checks follow: the newest (which moves on as ADIF Lint learns newer ones), or a fixed older one.
    _adifVersion = [[NSPopUpButton alloc] initWithFrame:NSZeroRect pullsDown:NO];
    _adifVersion.identifier = @"settings.adifversion.popup";
    for (const auto &[value, title] : adifhost::adifVersionChoices()) {
        [_adifVersion addItemWithTitle:ADIFString(title)];
        _adifVersion.lastItem.representedObject = ADIFString(value);
    }
    _adifVersion.target = self;
    _adifVersion.action = @selector(adifVersionChosen:);
    // What the version does, under its name: the row's note (the Settings plan's section 5).
    NSString *help = T(@"The ADIF version the problem marks, Check Log and autocomplete follow, and the one the logs ADIF Lint "
                       @"writes declare. Choose an older one when your logs must suit a program that reads it: fields and "
                       @"values that came later are marked, with the version that brought them. Each log's ADIF_VER checks "
                       @"every log against the version it declares. Check Log offers the same choice.");
    // Newer versions: adif.org.uk looked at each week (or now); one published is read into the checks (SpecUpdate.h). One switch
    // turns the weekly look on and off (HIG, Toggles).
    _adifUpdate = wrapping(@"", NSFont.smallSystemFontSize, theme::faint());
    _adifUpdate.identifier = @"settings.adifversion.update";
    _adifWeekly = [self toggleWithAction:@selector(adifWeeklyChanged:)];
    _adifWeekly.identifier = @"settings.adifversion.weekly";
    _adifWeekly.toolTip = T(@"Reads adif.org.uk's latest release number once a week; a new version's files are downloaded, read into the checks "
                            @"and tried on its own test QSOs. Not offline or on a slow connection.");
    NSStackView *weeklyRow = settingRow(label(@"settings.adifversion", @"settings.adifversion.weekly"), nil, nil, @[ _adifWeekly ]);
    _adifCheck = [NSButton buttonWithTitle:label(@"settings.adifversion", @"settings.adifversion.check") target:self action:@selector(adifCheckNow:)];
    _adifCheck.identifier = @"settings.adifversion.check";
    if (!_adifUpdateObserver) {
        __weak ADIFLintingPage *weakSelf = self;
        _adifUpdateObserver = ui::observeOnMain(ADIFSpecUpdateChangedNotification, nil, self, ^(NSNotification *) { [weakSelf fillAdifUpdate]; });
    }
    // The version and the weekly look, each a row; Check Now on a row of its own at the trailing edge (Settings' button rows), what is
    // known of newer versions under it (its reason too while a look runs and Check Now is off).
    NSArray<NSView *> *rows = withRules(@[ withNoteBelow(settingRow(label(@"settings.adifversion", @"settings.adifversion.popup"), help, nil,
                                                                    @[ steady(_adifVersion) ])),
                                           weeklyRow ]);
    _adifVersionGroup = sectionGroup(groupTitle(@"settings.adifversion"), @"doc.text",
                                     [rows arrayByAddingObjectsFromArray:@[ trailingButtons(@[ _adifCheck ]), _adifUpdate ]],
                                     @"settings.adifversion", YES, nil);
    [self fillAdifUpdate];
    _adxSwitch = [self toggleWithAction:@selector(lintingOption:)];
    _adxSwitch.tag = 4;
    _adxSwitch.identifier = @"settings.adx.switch";
    // Its explanation is the switch's note, its details behind the i beside its name.
    _adxGroup = sectionGroup(groupTitle(@"settings.adx"), @"doc.richtext",
                             @[ settingRow(label(@"settings.adx", @"settings.adx.switch"),
                                           T(@"ADX is ADIF's XML form. With this on, .adx and other XML files are checked against the ADX schemas."),
                                           @"ADX is defined by the ADIF specification (adif.org). Off, XML files are not checked and their problem marks are "
                                           @"removed.",
                                           @[ _adxSwitch ]) ],
                             @"settings.adx", YES, nil);
}

// Check Log when a log opens.
- (NSStackView *)checkLogSection {
    _checkOnOpen = [self toggleWithAction:@selector(lintingOption:)];
    _checkOnOpen.tag = 5;
    _checkOnOpen.identifier = @"settings.checkonopen.switch";
    return sectionGroup(groupTitle(@"settings.checklog"), @"checklist",
                        @[ settingRow(label(@"settings.checklog", @"settings.checkonopen.switch"), nil, nil, @[ _checkOnOpen ]) ], @"settings.checklog",
                        YES, nil);
}

// The rules ADIF Lint checks: what each finding's code names, and a link to their list, to read (nothing on it is set here).
- (NSStackView *)rulesSection {
    NSTextField *help = wrapping(@"Each problem ADIF Lint finds names its rule by a code, as Check Log groups them. The list of rules says where "
                                 @"each comes from in the ADIF specification, the formats it applies to, and what a conforming file does.",
                                 NSFont.smallSystemFontSize, theme::faint());
    NSButton *link = [NSButton buttonWithTitle:label(@"settings.rules", @"settings.rules.link") target:self action:@selector(openRules:)];
    link.identifier = @"settings.rules.link";
    link.bordered = NO;
    link.contentTintColor = NSColor.linkColor;  // AppKit: "Use this color for links in your app"
    link.toolTip = T(@"docs/RULES.md, on the project's page in your browser");
    return sectionGroup(groupTitle(@"settings.rules"), @"list.bullet.rectangle", @[ help, trailingButtons(@[ link ]) ], @"settings.rules", YES, nil);
}

- (void)openRules:(id)sender {
    // Offline Mode refuses it, saying why on Settings' window (or the panel's its section is lent to).
    NSWindow *window = [sender window];
    ADIFOpenURL(kRulesUrl, ^(NSString *why) { ui::tellNotOpened(window, why); });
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
    _adifUpdate.stringValue = adifupdates::checking() ? T(@"Looking at adif.org.uk…") : ADIFString(adifupdates::status());
    _adifWeekly.state = adifupdates::weekly() ? NSControlStateValueOn : NSControlStateValueOff;
    _adifCheck.enabled = !adifupdates::checking();
}

- (void)adifWeeklyChanged:(NSSwitch *)sender {
    adifupdates::setWeekly(sender.state == NSControlStateValueOn);
}

- (void)adifCheckNow:(id)sender {
    __weak ADIFLintingPage *weakSelf = self;
    adifupdates::checkNow(^(BOOL, NSString *message) {
        ADIFLintingPage *me = weakSelf;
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

// A switch's setting, as the editor's options are set (adifhost::setEditorOption: 4 ADX, 5 Check Log when a log opens).
- (void)lintingOption:(NSSwitch *)sender {
    adifhost::setEditorOption(sender.tag, sender.state == NSControlStateValueOn);
    [self summarize];
}

- (void)setCheckLogOnOpen:(BOOL)on {
    _checkOnOpen.state = on ? NSControlStateValueOn : NSControlStateValueOff;
    [self summarize];
}

- (void)setAdxCheck:(BOOL)on {
    _adxSwitch.state = on ? NSControlStateValueOn : NSControlStateValueOff;
}

// What its groups' headings say (Settings' summarize): the ADIF version the checks follow.
- (void)summarizeGroups {
    [self say:[_adifVersion.selectedItem.representedObject isEqual:@"file"] ? T(@"each log's ADIF_VER")
                                                                          : TF(@"ADIF {version}", @{@"version" : @(adif::specVersion())})
      ofGroup:@"settings.adifversion"];
}

+ (settingssearch::Entries)searchEntries {
    return entries();
}

@end
