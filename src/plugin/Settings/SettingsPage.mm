// The base of Settings' pages (SettingsPage.h): its view, its groups and its sections in panels of their own, and what it passes
// on to Settings; and the rows, sections and cards the pages are made of.
#import "Settings/SettingsPage.h"
#import "Settings/SettingsInternal.h"
#import "Settings/SettingsWindowInternal.h"

#import "UI/Theme.h"
#import "UI/Cards.h"
#import "UI/Controls.h"
#import "UI/Pills.h"
#import "UI/WrapRow.h"
#import "Windowing/Panels.h"
#import "Foundation/L10n.h"

#include <objc/message.h>

#include <functional>

using namespace settingsinternal;

@interface ADIFSettingRow ()
- (instancetype)initWithName:(NSString *)label note:(NSString *)note details:(NSString *)details controls:(NSArray<NSView *> *)controls;
@end

namespace settingsinternal {

// The one setting's row a group's view is (a row, or a row with its note under it: withNoteBelow), else nil.
static ADIFSettingRow *soleRow(NSView *v) {
    if ([v isKindOfClass:ADIFSettingRow.class]) return (ADIFSettingRow *)v;
    NSStackView *unit = [v isKindOfClass:NSStackView.class] ? (NSStackView *)v : nil;
    return [unit.arrangedSubviews.firstObject isKindOfClass:ADIFSettingRow.class] && unit.arrangedSubviews.count <= 2
               ? (ADIFSettingRow *)unit.arrangedSubviews.firstObject
               : nil;
}

// A settings group has a persistent heading and a flat body; a push button goes in a row of its own, at the trailing edge.
ADIFSettingsGroup *sectionGroup(NSString *title, NSString *symbol, NSArray<NSView *> *views, NSString *identifier, BOOL card, NSView *control) {
    NSMutableArray<NSView *> *parts = [NSMutableArray array];
    for (NSView *v in views) {
        // A push button sits in a row of its own size at the trailing edge (Settings' button rows trail), not stretched across the
        // card; checkboxes and popups fill it.
        bool push = [v isKindOfClass:NSButton.class] && ![v isKindOfClass:ADIFWrappingCheckbox.class] && ![v isKindOfClass:NSPopUpButton.class];
        [parts addObject:push ? trailingButtons(@[ v ]) : v];
    }
    NSStackView *body = [[NSStackView alloc] initWithFrame:NSZeroRect];
    body.detachesHiddenViews = YES;
    body.translatesAutoresizingMaskIntoConstraints = NO;
    for (NSView *part in parts) [body addArrangedSubview:part];
    // An i not named by its row (a group's explanation) is named by the group.
    std::function<void(NSView *)> name = [&](NSView *v) {
        if (ADIFInfoButton *info = [v isKindOfClass:ADIFInfoButton.class] ? (ADIFInfoButton *)v : nil; info && !info.about && !info.aboutLabel)
            info.about = T(title);
        for (NSView *sub in v.subviews) name(sub);
    };
    name(body);
    body.orientation = NSUserInterfaceLayoutOrientationVertical;
    body.alignment = NSLayoutAttributeLeading;
    body.spacing = 10;
    for (NSView *v in parts) {
        [v.widthAnchor constraintEqualToAnchor:body.widthAnchor].active = YES;
        [v setContentCompressionResistancePriority:200 forOrientation:NSLayoutConstraintOrientationHorizontal];  // the panel's width rules
    }
    NSTextField *heading = [NSTextField labelWithString:T(title)];
    heading.font = theme::title3(NSFontWeightSemibold);
    NSStackView *header = [[NSStackView alloc] initWithFrame:NSZeroRect];
    header.detachesHiddenViews = YES;
    header.translatesAutoresizingMaskIntoConstraints = NO;
    header.orientation = NSUserInterfaceLayoutOrientationHorizontal;
    header.alignment = NSLayoutAttributeCenterY;
    header.spacing = 7;
    header.edgeInsets = NSEdgeInsetsMake(0, 0, 0, 4);  // keeps the status pill's trailing end inside the heading
    if (symbol.length) {
        NSImageView *icon = [NSImageView imageViewWithImage:[NSImage imageWithSystemSymbolName:symbol accessibilityDescription:nil] ?: [NSImage new]];
        icon.symbolConfiguration = [NSImageSymbolConfiguration configurationWithPointSize:13 weight:NSFontWeightRegular];
        icon.contentTintColor = theme::faint();
        [icon.widthAnchor constraintEqualToConstant:18].active = YES;
        [header addView:icon inGravity:NSStackViewGravityLeading];
    }
    [heading setContentCompressionResistancePriority:NSLayoutPriorityDefaultLow forOrientation:NSLayoutConstraintOrientationHorizontal];
    heading.lineBreakMode = NSLineBreakByTruncatingTail;
    [header addView:heading inGravity:NSStackViewGravityLeading];
    ADIFStatusPill *summary = [ADIFStatusPill pill];
    summary.font = theme::small();
    summary.textColor = theme::faint();
    summary.hidden = YES;
    summary.lineBreakMode = NSLineBreakByTruncatingTail;
    [header addView:summary inGravity:NSStackViewGravityTrailing];
    if (control) [header addView:control inGravity:NSStackViewGravityTrailing];  // a button (Add...), at the heading's trailing end
    // A card holding one row named as the card says its name once, the row's: its heading isn't shown (General's Night Mode, Offline
    // Mode, Slow Network Connection, Language), as System Settings sets a row of its own in a group of its own with no title over it.
    // The group keeps its title for search's results and the links to it.
    ADIFSettingRow *only = views.count == 1 ? soleRow(views.firstObject) : nil;
    if (card && !control && [only.name.stringValue isEqualToString:heading.stringValue]) header.hidden = YES;

    // A card's settings sit in a rounded card, inset from its edges; a flat section has none.
    NSView *content = body;
    if (card) {
        ADIFSettingsCard *box = [[ADIFSettingsCard alloc] initWithFrame:NSZeroRect];
        box.translatesAutoresizingMaskIntoConstraints = NO;
        [box addSubview:body];
        [NSLayoutConstraint activateConstraints:@[
            [body.topAnchor constraintEqualToAnchor:box.topAnchor constant:12],
            [body.bottomAnchor constraintEqualToAnchor:box.bottomAnchor constant:-12],
            [body.leadingAnchor constraintEqualToAnchor:box.leadingAnchor constant:14],
            [body.trailingAnchor constraintEqualToAnchor:box.trailingAnchor constant:-14],
        ]];
        content = box;
    }
    ADIFSettingsGroup *group = [[ADIFSettingsGroup alloc] initWithFrame:NSZeroRect];
    group.translatesAutoresizingMaskIntoConstraints = NO;
    [group addArrangedSubview:header];
    [group addArrangedSubview:content];
    // Why its rows are dimmed, said once under them for the rows that share a reason (sayReasons), set in as a card's text is.
    NSStackView *under = [NSStackView stackViewWithViews:@[ group.reasonNote ]];
    under.edgeInsets = NSEdgeInsetsMake(0, card ? 14 : 0, 0, card ? 14 : 0);
    under.detachesHiddenViews = YES;
    group.reasonNote.identifier = [identifier stringByAppendingString:@".reason"];
    [group addArrangedSubview:under];
    group.detachesHiddenViews = YES;
    group.orientation = NSUserInterfaceLayoutOrientationVertical;
    group.alignment = NSLayoutAttributeLeading;
    group.spacing = 8;
    group.identifier = identifier;
    [header.widthAnchor constraintEqualToAnchor:group.widthAnchor].active = YES;
    [content.widthAnchor constraintEqualToAnchor:group.widthAnchor].active = YES;
    [under.widthAnchor constraintEqualToAnchor:group.widthAnchor].active = YES;
    [group sayReasons];
    return group;
}

// A setting's row (SettingsInternal.h): the name over its note, leading, wrapping at the width left (a name with an i: one line, the
// i right after it); the controls trailing, at their own size.
ADIFSettingRow *settingRow(NSString *label, NSString *note, NSString *details, NSArray<NSView *> *controls) {
    return [[ADIFSettingRow alloc] initWithName:label note:note details:details controls:controls];
}

NSView *steady(NSView *control) {
    [control.widthAnchor constraintEqualToConstant:260].active = YES;
    return control;
}

NSStackView *withNoteBelow(ADIFSettingRow *row) {
    NSTextField *note = row.note;
    NSStackView *column = (NSStackView *)note.superview;
    [column removeArrangedSubview:note];
    [note removeFromSuperview];
    NSStackView *unit = [NSStackView stackViewWithViews:@[ row, note ]];
    unit.orientation = NSUserInterfaceLayoutOrientationVertical;
    unit.alignment = NSLayoutAttributeLeading;
    unit.spacing = 4;
    unit.detachesHiddenViews = YES;
    for (NSView *v in @[ row, note ]) [v.widthAnchor constraintEqualToAnchor:unit.widthAnchor].active = YES;
    return unit;
}

ADIFWrapRow *trailingButtons(NSArray<NSView *> *buttons) {
    ADIFWrapRow *row = [ADIFWrapRow buttonRow];
    for (NSView *b in buttons) [row addTrailing:b];
    return row;
}

// A dataset's row (SettingsInternal.h): its settingRow with the pill and the actions, then its status and its parts under it.
NSStackView *downloadRow(NSString *ident, NSString *name, NSString *purpose, NSString *details, NSArray<NSButton *> *actions,
                         NSTextField *status, NSView *parts) {
    ADIFStatusPill *pill = [ADIFStatusPill pill];  // empty: the group's summary, which the page fills (say:ofGroup:)
    NSStackView *row = settingRow(name, purpose, details, [@[ pill ] arrayByAddingObjectsFromArray:actions]);
    NSStackView *block = [NSStackView stackViewWithViews:@[ row ]];
    block.orientation = NSUserInterfaceLayoutOrientationVertical;
    block.alignment = NSLayoutAttributeLeading;
    block.spacing = 8;
    block.detachesHiddenViews = YES;
    block.identifier = ident;
    NSStackView *under = [[NSStackView alloc] initWithFrame:NSZeroRect];  // its status, then its parts: the group's body
    under.orientation = NSUserInterfaceLayoutOrientationVertical;
    under.alignment = NSLayoutAttributeLeading;
    under.spacing = 10;
    under.detachesHiddenViews = YES;
    NSMutableArray<NSView *> *below = [NSMutableArray array];
    if (status) [below addObject:status];
    if (parts) [below addObject:parts];
    for (NSView *v in below) {
        [under addArrangedSubview:v];
        [v.widthAnchor constraintEqualToAnchor:under.widthAnchor].active = YES;
        [v setContentCompressionResistancePriority:200 forOrientation:NSLayoutConstraintOrientationHorizontal];
    }
    [block addArrangedSubview:under];
    for (NSView *v in @[ row, under ]) [v.widthAnchor constraintEqualToAnchor:block.widthAnchor].active = YES;
    return block;
}

// A hairline between a page's sections.
NSBox *settingsRule() {
    NSBox *rule = [NSBox new];
    rule.boxType = NSBoxSeparator;
    rule.translatesAutoresizingMaskIntoConstraints = NO;
    return rule;
}

NSArray<NSView *> *withRules(NSArray<NSView *> *rows) {
    NSMutableArray<NSView *> *out = [NSMutableArray array];
    for (NSView *row in rows) {
        if (out.count) [out addObject:settingsRule()];
        [out addObject:row];
    }
    return out;
}

// A card's explanation label, with an i beside it for the details (credits, licence, sources, instructions).
NSView *explainedLabel(NSTextField *t, NSString *details, NSString *about) {
    if (!details.length) return t;
    ADIFInfoButton *info = [ADIFInfoButton infoWithDetails:details];
    info.about = about;  // none: its group's name (sectionGroup)
    NSStackView *row = [NSStackView stackViewWithViews:@[ t, info ]];
    row.orientation = NSUserInterfaceLayoutOrientationHorizontal;
    row.alignment = NSLayoutAttributeTop;
    row.spacing = 8;
    return row;
}

// A card's explanation: what its settings are for, and an i beside it for the details.
NSView *explained(NSString *text, NSString *details) {
    return explainedLabel(wrapping(text, NSFont.smallSystemFontSize, theme::faint()), details);
}




// A downloaded area as a card: its name and status pill (the pill at the heading's trailing edge), its summary, and a footnote
// along the bottom with Remove at the lower right. A graphic, when given, sits at the leading edge, centred on the card's height.
ADIFSettingsCard *areaCard(NSString *name, NSString *status, BOOL positive, NSString *summary, NSString *details,
                                  NSString *footnote, NSView *graphic, NSButton *remove) {
    NSTextField *title = [NSTextField labelWithString:name];
    title.font = [NSFont systemFontOfSize:NSFont.systemFontSize weight:NSFontWeightSemibold];
    title.lineBreakMode = NSLineBreakByTruncatingTail;
    ADIFStatusPill *pill = [ADIFStatusPill pill];
    pill.stringValue = status;
    [pill setPositive:positive];
    NSStackView *heading = [[NSStackView alloc] initWithFrame:NSZeroRect];
    heading.orientation = NSUserInterfaceLayoutOrientationHorizontal;
    heading.alignment = NSLayoutAttributeCenterY;
    heading.spacing = 6;
    heading.detachesHiddenViews = YES;
    [heading addView:title inGravity:NSStackViewGravityLeading];
    if (details.length) {
        ADIFInfoButton *info = [ADIFInfoButton infoWithDetails:details];
        info.aboutLabel = title;
        [heading addView:info inGravity:NSStackViewGravityLeading];
    }
    [heading addView:pill inGravity:NSStackViewGravityTrailing];

    NSTextField *text = [NSTextField wrappingLabelWithString:summary ?: @""];
    text.font = [NSFont systemFontOfSize:NSFont.smallSystemFontSize];
    text.textColor = theme::faint();
    text.hidden = summary.length == 0;

    NSTextField *foot = [NSTextField labelWithString:footnote ?: @""];
    foot.font = theme::footnote();
    foot.textColor = NSColor.tertiaryLabelColor;
    foot.lineBreakMode = NSLineBreakByTruncatingTail;
    foot.hidden = footnote.length == 0;
    NSStackView *footer = [[NSStackView alloc] initWithFrame:NSZeroRect];
    footer.orientation = NSUserInterfaceLayoutOrientationHorizontal;
    footer.alignment = NSLayoutAttributeCenterY;
    footer.spacing = 8;
    footer.detachesHiddenViews = YES;
    [footer addView:foot inGravity:NSStackViewGravityLeading];
    if (remove) [footer addView:remove inGravity:NSStackViewGravityTrailing];
    footer.hidden = footnote.length == 0 && !remove;

    NSStackView *column = [NSStackView stackViewWithViews:@[ heading, text, footer ]];
    column.orientation = NSUserInterfaceLayoutOrientationVertical;
    column.alignment = NSLayoutAttributeLeading;
    column.spacing = 6;
    column.detachesHiddenViews = YES;
    column.translatesAutoresizingMaskIntoConstraints = NO;

    ADIFSettingsCard *card = [[ADIFSettingsCard alloc] initWithFrame:NSZeroRect];
    card.translatesAutoresizingMaskIntoConstraints = NO;
    [card addSubview:column];
    NSMutableArray<NSLayoutConstraint *> *constraints = [NSMutableArray arrayWithArray:@[
        [column.topAnchor constraintEqualToAnchor:card.topAnchor constant:12],
        [column.bottomAnchor constraintEqualToAnchor:card.bottomAnchor constant:-12],
        [column.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-14],
    ]];
    if (graphic) {
        graphic.translatesAutoresizingMaskIntoConstraints = NO;
        [card addSubview:graphic];
        [constraints addObjectsFromArray:@[
            [graphic.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:14],
            [graphic.centerYAnchor constraintEqualToAnchor:card.centerYAnchor],
            [graphic.widthAnchor constraintEqualToConstant:104],
            [graphic.heightAnchor constraintEqualToConstant:80],
            [column.leadingAnchor constraintEqualToAnchor:graphic.trailingAnchor constant:14],
            [card.heightAnchor constraintGreaterThanOrEqualToConstant:104],
        ]];
    } else {
        [constraints addObject:[column.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:14]];
    }
    [NSLayoutConstraint activateConstraints:constraints];
    for (NSView *v in @[ heading, text, footer ]) [v.widthAnchor constraintEqualToAnchor:column.widthAnchor].active = YES;
    return card;
}

}  // namespace settingsinternal

@implementation ADIFSettingsDocument
- (BOOL)isFlipped {
    return YES;
}
@end

@implementation ADIFAreaButton
@end

@implementation ADIFSettingsGroup

- (instancetype)initWithFrame:(NSRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    _reasonNote = ADIFWrappingLabel();
    _reasonNote.font = theme::callout();
    _reasonNote.textColor = NSColor.secondaryLabelColor;
    _reasonNote.hidden = YES;
    return self;
}

// Every row in it (its card's, and those of the cards in it), in order.
static void collectRows(NSView *v, NSMutableArray<ADIFSettingRow *> *rows) {
    for (NSView *sub in v.subviews) {
        if ([sub isKindOfClass:ADIFSettingRow.class]) [rows addObject:(ADIFSettingRow *)sub];
        collectRows(sub, rows);
    }
}

// A reason two or more of its dimmed rows share is said once, under the group (each such reason a line, in the rows' order), those
// rows' notes saying what they say otherwise; a reason only one row has stays in that row's note.
- (void)sayReasons {
    NSMutableArray<ADIFSettingRow *> *rows = [NSMutableArray array];
    collectRows(self, rows);
    NSCountedSet<NSString *> *reasons = [NSCountedSet set];
    for (ADIFSettingRow *row in rows)
        if (!row.available && row.reason.length) [reasons addObject:row.reason];
    NSMutableArray<NSString *> *shared = [NSMutableArray array];
    for (ADIFSettingRow *row in rows)
        if (!row.available && [reasons countForObject:row.reason ?: @""] > 1 && ![shared containsObject:row.reason]) [shared addObject:row.reason];
    for (ADIFSettingRow *row in rows) {
        BOOL said = !row.available && [shared containsObject:row.reason ?: @""];
        if (row.reasonSaidByGroup != said) row.reasonSaidByGroup = said;
    }
    NSString *line = [shared componentsJoinedByString:@"\n"];
    _reasonNote.stringValue = line;
    _reasonNote.hidden = !line.length;
    _reasonNote.superview.hidden = !line.length;  // the line's place too: no gap under a group that says nothing
}

@end

@implementation ADIFSettingRow {
    NSString *_ownNote;  // what the note says while the row is available
}

- (instancetype)initWithName:(NSString *)label note:(NSString *)note details:(NSString *)details controls:(NSArray<NSView *> *)controls {
    if (!(self = [super initWithFrame:NSZeroRect])) return nil;
    _controls = [controls copy] ?: @[];
    _available = YES;
    _ownNote = [note copy] ?: @"";
    NSView *title;
    NSLayoutConstraint *titleWidth;
    if (details.length) {  // one line, the i right after it
        _name = [NSTextField labelWithString:label ?: @""];
        _name.lineBreakMode = NSLineBreakByTruncatingTail;
        ADIFInfoButton *info = [ADIFInfoButton infoWithDetails:details];
        info.aboutLabel = _name;  // named as the row is, then and when it is renamed
        NSStackView *named = [NSStackView stackViewWithViews:@[ _name, info ]];
        named.orientation = NSUserInterfaceLayoutOrientationHorizontal;
        named.alignment = NSLayoutAttributeCenterY;
        named.spacing = 6;
        title = named;
    } else {  // as long as it needs, on as many lines as the room left asks
        _name = ADIFWrappingLabel();
        _name.stringValue = label ?: @"";
        title = _name;
    }
    _name.font = theme::body(NSFontWeightMedium);
    _note = ADIFWrappingLabel();
    _note.font = theme::callout();
    _note.textColor = NSColor.secondaryLabelColor;
    _note.stringValue = _ownNote;
    _note.hidden = _ownNote.length == 0;
    NSStackView *column = [NSStackView stackViewWithViews:@[ title, _note ]];
    column.orientation = NSUserInterfaceLayoutOrientationVertical;
    column.alignment = NSLayoutAttributeLeading;
    column.spacing = 2;
    column.detachesHiddenViews = YES;
    [_note.widthAnchor constraintEqualToAnchor:column.widthAnchor].active = YES;
    titleWidth = details.length ? [title.widthAnchor constraintLessThanOrEqualToAnchor:column.widthAnchor]  // the name its own width
                                : [title.widthAnchor constraintEqualToAnchor:column.widthAnchor];
    titleWidth.active = YES;
    [column setContentHuggingPriority:1 forOrientation:NSLayoutConstraintOrientationHorizontal];  // it takes the row's room
    [column setContentCompressionResistancePriority:200 forOrientation:NSLayoutConstraintOrientationHorizontal];
    [self addArrangedSubview:column];
    self.orientation = NSUserInterfaceLayoutOrientationHorizontal;
    self.distribution = NSStackViewDistributionFill;
    self.alignment = NSLayoutAttributeCenterY;
    self.spacing = 12;
    self.detachesHiddenViews = YES;  // an action not offered now takes no room
    for (NSView *control in _controls) {
        [control setContentHuggingPriority:NSLayoutPriorityRequired forOrientation:NSLayoutConstraintOrientationHorizontal];
        [control setContentCompressionResistancePriority:NSLayoutPriorityRequired forOrientation:NSLayoutConstraintOrientationHorizontal];
        if ([control isKindOfClass:NSSwitch.class]) control.accessibilityLabel = label;  // VoiceOver's name for it
        [self addArrangedSubview:control];
    }
    return self;
}

- (void)setNoteText:(NSString *)text {
    _ownNote = [text copy] ?: @"";
    [self showNote];
}

// Its note: why it can't be used now, unless its group says that once; else what it says otherwise.
- (void)showNote {
    BOOL why = !_available && _reason.length && !_reasonSaidByGroup;
    _note.stringValue = why ? _reason : _ownNote;
    _note.hidden = _note.stringValue.length == 0;
}

- (void)setReasonSaidByGroup:(BOOL)said {
    _reasonSaidByGroup = said;
    [self showNote];
}

// Every control of the row, those inside a control's own stack too (a folder's path and its Choose...).
static void enable(NSView *v, BOOL on) {
    if ([v isKindOfClass:NSControl.class] && ![v isKindOfClass:NSTextField.class]) ((NSControl *)v).enabled = on;
    else if ([v isKindOfClass:NSTextField.class] && ((NSTextField *)v).editable) ((NSTextField *)v).enabled = on;
    else
        for (NSView *sub in v.subviews) enable(sub, on);
}

- (void)setAvailable:(BOOL)available reason:(NSString *)reason {
    _available = available;
    _reason = available ? nil : [reason copy];
    for (NSView *control in _controls) enable(control, available);
    _name.textColor = available ? NSColor.labelColor : NSColor.disabledControlTextColor;
    _note.textColor = available ? NSColor.secondaryLabelColor : NSColor.disabledControlTextColor;
    self.toolTip = available ? nil : reason;
    [self showNote];
    for (NSView *v = self.superview; v; v = v.superview)
        if ([v isKindOfClass:ADIFSettingsGroup.class]) {
            [(ADIFSettingsGroup *)v sayReasons];
            break;
        }
}

@end

@implementation ADIFSettingsPage {
    NSMutableDictionary<NSString *, NSStackView *> *_groups;
    NSMutableDictionary<NSString *, NSStackView *> *_groupBodies, *_groupHeaders;
    NSMutableDictionary<NSString *, NSTextField *> *_groupSummaries;
    NSMutableDictionary<NSString *, NSStackView *> *_taken;  // a section's controls, in their panel
    NSMutableDictionary<NSString *, NSView *> *_away;        // in its place here: where they are
}

- (instancetype)initWithSettings:(ADIFSettingsWindow *)settings {
    if (!(self = [super initWithNibName:nil bundle:nil])) return nil;
    _settings = settings;
    _groups = [NSMutableDictionary dictionary];
    _groupBodies = [NSMutableDictionary dictionary];
    _groupHeaders = [NSMutableDictionary dictionary];
    _groupSummaries = [NSMutableDictionary dictionary];
    return self;
}

// Its sections with a rule between them, hidden until the page is chosen; made here, with no nib.
- (void)loadView {
    NSStackView *page = [[NSStackView alloc] initWithFrame:NSZeroRect];
    page.detachesHiddenViews = YES;
    page.translatesAutoresizingMaskIntoConstraints = NO;
    for (NSView *section in [self sections]) {
        if (page.arrangedSubviews.count) [page addArrangedSubview:settingsRule()];
        [page addArrangedSubview:section];
    }
    page.orientation = NSUserInterfaceLayoutOrientationVertical;
    page.alignment = NSLayoutAttributeLeading;
    page.spacing = 18;
    for (NSView *section in page.arrangedSubviews)
        [section.widthAnchor constraintEqualToAnchor:page.widthAnchor].active = YES;
    page.hidden = YES;
    self.view = page;
}

- (NSArray<NSView *> *)sections {
    return @[];
}

- (void)registerGroup:(NSStackView *)group {
    NSString *ident = group.identifier;
    _groups[ident] = group;
    _groupHeaders[ident] = group.arrangedSubviews.firstObject;
    NSView *content = group.arrangedSubviews.count > 1 ? group.arrangedSubviews[1] : nil;  // a card's rows are inside it
    _groupBodies[ident] = [content isKindOfClass:ADIFSettingsCard.class] ? (NSStackView *)content.subviews.firstObject : (NSStackView *)content;
    NSStackView *header = _groupHeaders[ident];
    for (NSView *v in header.arrangedSubviews)
        if ([v isKindOfClass:NSTextField.class] && ((NSTextField *)v).stringValue.length == 0) _groupSummaries[ident] = (NSTextField *)v;
}

- (NSStackView *)groupNamed:(NSString *)ident {
    return _groups[ident];
}

// A group's summary, in its heading: hidden when there is nothing to say.
- (void)say:(NSString *)text ofGroup:(NSString *)ident {
    NSTextField *summary = self->_groupSummaries[ident];
    summary.stringValue = text ?: @"";
    summary.hidden = summary.stringValue.length == 0;
}

// A group's status pill: green when what it covers is set up or on.
- (void)markGroup:(NSString *)ident positive:(BOOL)positive {
    ADIFStatusPill *pill = (ADIFStatusPill *)self->_groupSummaries[ident];
    if ([pill isKindOfClass:ADIFStatusPill.class]) pill.positive = positive;
}

- (void)markGroup:(NSString *)ident busy:(BOOL)busy {
    ADIFStatusPill *pill = (ADIFStatusPill *)self->_groupSummaries[ident];
    if ([pill isKindOfClass:ADIFStatusPill.class]) pill.busy = busy;
}

- (void)markGroup:(NSString *)ident failed:(BOOL)failed {
    ADIFStatusPill *pill = (ADIFStatusPill *)self->_groupSummaries[ident];
    if ([pill isKindOfClass:ADIFStatusPill.class]) pill.failed = failed;
}

// A group's main button goes in its heading, beside its status pill, as a row's action does in System Settings.
- (void)putInHeader:(NSButton *)button ofGroup:(NSString *)ident {
    NSStackView *body = _groupBodies[ident];
    NSView *holder = button.superview;  // the row sectionStack put it in, if it is a push button's
    if ([holder isKindOfClass:ADIFWrapRow.class] && holder.superview == body) [holder removeFromSuperview];
    [button removeFromSuperview];
    button.translatesAutoresizingMaskIntoConstraints = NO;
    [_groupHeaders[ident] addView:button inGravity:NSStackViewGravityTrailing];
}

- (void)summarizeGroups {
}

// A match inside a card (an account's field, a source's switch, a pipeline's part) shows with its card opened, and the cards round it.
- (void)revealMatch:(NSView *)match {
    for (NSView *v = match.superview; v && v != self.view; v = v.superview)
        if ([v respondsToSelector:@selector(setExpanded:)] && [v respondsToSelector:@selector(expanded)] &&
            !((BOOL (*)(id, SEL))objc_msgSend)(v, @selector(expanded)))
            ((void (*)(id, SEL, BOOL))objc_msgSend)(v, @selector(setExpanded:), YES);
}

+ (settingssearch::Entries)searchEntries {
    return {};
}

// Every switch in Settings: the mini size, in proportion to the cards' headings, so that a row's switch (Editor,
// General, Database) and a card's (accounts, applications, spot sources) are the same size. Its action is called
// when it changes.
- (NSSwitch *)toggleWithAction:(SEL)action {
    NSSwitch *toggle = [[NSSwitch alloc] initWithFrame:NSZeroRect];
    toggle.controlSize = NSControlSizeMini;
    toggle.target = self;
    toggle.action = action;
    return toggle;
}

// Asks before what can't be taken back, as a sheet on the window the asking control is in: only that window waits for the answer, and
// the question stays with what it is about (HIG, Sheets: "A sheet helps people perform a scoped task that's closely related to their
// current context"). That is Settings' window, or a panel's (or the Operating Console's, docked) for a section lent to it, whose
// controls aren't in Settings then. `action` is the button that does it, marked
// destructive (HIG, Alerts: "Use the destructive style to identify a button that performs a destructive action"; NSButton's
// hasDestructiveAction, macOS 11, which also keeps it from being pressed by accident: on this Mac it takes Return away from it); Cancel
// answers Escape and is never the default (HIG, Alerts: "you don't want to make a Cancel button the default button"). `go` runs on the
// first. A window that has a sheet up already queues this one until it ends (NSWindow's beginSheet:). With no window, app-modal.
- (void)ask:(NSString *)message details:(NSString *)details action:(NSString *)action from:(NSView *)control then:(void (^)(void))go {
    NSAlert *alert = [[NSAlert alloc] init];
    alert.messageText = message;
    alert.informativeText = details;
    [alert addButtonWithTitle:action];
    [alert addButtonWithTitle:T(@"Cancel")];
    alert.buttons[0].hasDestructiveAction = YES;
    // Escape in every language: NSAlert gives it only to a button titled "Cancel" (NSAlert's buttons, AppKit's documentation), so a
    // translated one ("Abbrechen") had no key at all (measured, macOS 27.2).
    alert.buttons[1].keyEquivalent = @"\e";
    NSWindow *window = control.window ?: self.settings.view.window;
    if (!window) {
        if ([alert runModal] == NSAlertFirstButtonReturn) go();
        return;
    }
    [alert beginSheetModalForWindow:window
                  completionHandler:^(NSModalResponse r) {
                      if (r == NSAlertFirstButtonReturn) go();
                  }];
}

- (void)summarize {
    [self.settings summarize];
}

- (BOOL)offScreen {
    NSWindow *w = self.settings.view.window;
    return !w.visible && !w.miniaturized;
}

- (void)fillIfStale {
    self.stale = NO;
}

- (void)selectCategory:(NSString *)key {
    [self.settings selectCategory:key];
}

- (void)openGroup:(NSString *)ident {
    [self.settings openGroup:ident];
}

// ── Sections as panels of their own ──

- (NSView *)takeSection:(NSString *)ident {
    if (!_taken) _taken = [NSMutableDictionary dictionary], _away = [NSMutableDictionary dictionary];
    if (_taken[ident]) return _taken[ident];
    NSStackView *body = _groupBodies[ident];
    if (!body) return nil;
    NSStackView *out = [NSStackView stackViewWithViews:@[]];
    out.orientation = NSUserInterfaceLayoutOrientationVertical;
    out.detachesHiddenViews = YES;
    out.alignment = NSLayoutAttributeLeading;
    out.spacing = body.spacing;
    out.identifier = [ident stringByAppendingString:@".panel"];
    out.translatesAutoresizingMaskIntoConstraints = NO;
    for (NSView *v in [body.arrangedSubviews copy]) {
        [body removeArrangedSubview:v];
        [v removeFromSuperview];
        [out addArrangedSubview:v];
        [v.widthAnchor constraintEqualToAnchor:out.widthAnchor].active = YES;
    }
    NSTextField *where = wrapping(@"Shown in a panel of its own.", NSFont.smallSystemFontSize, theme::faint());
    NSButton *show = [NSButton buttonWithTitle:T(@"Show It") target:nil action:nil];
    show.identifier = [ident stringByAppendingString:@".showpanel"];
    __weak ADIFSettingsPage *me = self;
    NSString *name = [ident copy];
    ADIFOnAction(show, ^{
        ADIFSettingsPage *panel = me;
        [panel showSectionPanel:name];
    });
    NSStackView *note = [NSStackView stackViewWithViews:@[ where, show ]];
    note.spacing = kADIFSpacing;
    note.identifier = [ident stringByAppendingString:@".away"];
    [body addArrangedSubview:note];
    [note.widthAnchor constraintEqualToAnchor:body.widthAnchor].active = YES;
    _taken[ident] = out, _away[ident] = note;
    return out;
}

- (void)returnSection:(NSString *)ident {
    NSStackView *out = _taken[ident];
    NSStackView *body = _groupBodies[ident];
    if (!out || !body) return;
    [body removeArrangedSubview:_away[ident]];
    [_away[ident] removeFromSuperview];
    for (NSView *v in [out.arrangedSubviews copy]) {
        [out removeArrangedSubview:v];
        [v removeFromSuperview];
        [body addArrangedSubview:v];
        [v.widthAnchor constraintEqualToAnchor:body.widthAnchor].active = YES;
    }
    [out removeFromSuperview];  // the empty stack, and its constraints, out of the panel's document: the next opening adds a new one
    [_taken removeObjectForKey:ident];
    [_away removeObjectForKey:ident];
}

- (void)offerPanel:(NSString *)ident tip:(NSString *)tip {
    NSButton *b = [NSButton buttonWithImage:[NSImage imageWithSystemSymbolName:@"macwindow.on.rectangle" accessibilityDescription:tip] target:nil action:nil];
    b.bordered = NO;
    b.contentTintColor = theme::faint();
    b.toolTip = tip;
    b.identifier = [ident stringByAppendingString:@".openpanel"];
    __weak ADIFSettingsPage *me = self;
    NSString *name = [ident copy];
    ADIFOnAction(b, ^{
        ADIFSettingsPage *panel = me;
        [panel showSectionPanel:name];
    });
    [_groupHeaders[ident] addView:b inGravity:NSStackViewGravityTrailing];
}

// Spot Sources and Your Station as panels of their own (through the Panels menu's calls).
- (void)showSectionPanel:(NSString *)ident {
    for (const panels::Spec &s : panels::all())  // the panel that is this section (the panel table's)
        if (s.section && [ident isEqualToString:s.section]) {
            panels::setShown(s.id, true);
            break;
        }
}

@end
