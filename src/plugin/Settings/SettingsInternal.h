// What the files of Settings share: the rows, sections and cards the pages are made of, and the views they all use.
#pragma once

#import "Settings/SettingsPage.h"
#import "Settings/Cards/SettingsCards.h"
#import "UI/Cards.h"
#import "UI/Controls.h"
#import "UI/Pills.h"
#import "UI/WrapRow.h"

#import "Services/Integrations.h"

#include <string>
#include <vector>

namespace ai = adif::integrations;
using integrations::Integration;
using integrations::Scope;

// Flipped, so the sections start at the top of the scroll view.
@interface ADIFSettingsDocument : NSView
@end

// A Remove button that knows which downloaded area (a POTA location, a Map region) its card is for.
@interface ADIFAreaButton : NSButton
@property(nonatomic, copy) NSString *area;
@end

/// A setting's row (the Settings plan's section 5), as settingRow makes it: its name, its note under the name, its controls at the
/// trailing edge. Its views are its own arranged views: the name's column (the name, or the name and its i, then the note), then each
/// control.
@interface ADIFSettingRow : NSStackView
@property(nonatomic, readonly) NSTextField *name;  ///< 13 pt, medium
@property(nonatomic, readonly) NSTextField *note;  ///< 12 pt, secondary; hidden while it has nothing to say
@property(nonatomic, readonly) NSArray<NSView *> *controls;
@property(nonatomic, readonly) BOOL available;     ///< NO while its controls can't be used (setAvailable:reason:)
@property(nonatomic, readonly, copy) NSString *reason;  ///< why not, while it isn't available; nil otherwise
/// Its group says its reason once, under the group, for the rows of it that share the reason (ADIFSettingsGroup): its note says what
/// it says otherwise (dimmed), the reason on its tooltip. Its group sets it.
@property(nonatomic) BOOL reasonSaidByGroup;
/// What its note says (nil or empty: none), shown while the row is available.
- (void)setNoteText:(NSString *)text;
/// Settings' rule for a row that can't be used now: its controls disabled, its name and note dimmed, and its note saying why
/// (`reason`, in the language shown) in place of what it says otherwise, the row's tooltip too; where other rows of its group can't be
/// used for the same reason, the group says it once instead, under the group (its tooltip still says it). Available again, it is as
/// it was.
- (void)setAvailable:(BOOL)available reason:(NSString *)reason;
@end

/// A group of settings, as sectionGroup makes it: its heading, then its views (in a card or flat), then a line under them that says
/// once each reason two or more of its dimmed rows share, a line each (the line's identifier: the group's, then ".reason"); hidden
/// while none do.
@interface ADIFSettingsGroup : NSStackView
@property(nonatomic, readonly) NSTextField *reasonNote;
/// Its rows' reasons looked at again (each row calls it when it is dimmed or not): a shared one said once under it, another by its row.
- (void)sayReasons;
@end

namespace settingsinternal {

using ui::settingsGlyph;  // UI/Pills.h: a category's symbol
// SettingsPage.mm: the rows, sections and cards the pages are made of.
ADIFSettingsGroup *sectionGroup(NSString *title, NSString *symbol, NSArray<NSView *> *views, NSString *identifier, BOOL card, NSView *control);
/// A setting's row as the Settings plan's section 5 draws one: its name (13 pt, medium; no colon; it wraps, but one with `details`, an
/// i beside it, is one line), and under the name a line saying what it does (`note`, 12 pt, secondary; nil: none), leading; its
/// controls at the trailing edge, in order, each at its own size (a popup's or a field's: steady()). A switch among them is named by
/// the row's name for VoiceOver. The row's views are its own arranged views (the name's column, then each control), so a group can
/// take it as its heading.
ADIFSettingRow *settingRow(NSString *label, NSString *note, NSString *details, NSArray<NSView *> *controls);
/// A popup's, a field's or a segmented control's width in a row: Settings' steady 260 points, so that a page's controls line up.
NSView *steady(NSView *control);
/// A row with a control at Settings' 260 points (a popup, a field) and its note under the whole row rather than in the name's column,
/// which beside such a control is too narrow for more than a few words: the row and its note, for a group's views. The note is still
/// the row's (`note`): what it says, and why the row is dimmed (setAvailable:reason:).
NSStackView *withNoteBelow(ADIFSettingRow *row);
/// A row of buttons at the trailing edge of its group (Settings' button rows trail; task windows' lead), in the order given, wrapping
/// onto further lines when the group is too narrow for them.
ADIFWrapRow *trailingButtons(NSArray<NSView *> *buttons);
/// A dataset's row on Reference Data (section 5's download card): settingRow's name, purpose and i, then a status pill (empty, for
/// the page to fill) and its actions (one shown at a time), trailing; under it, its status (what is installed, how a download goes,
/// why one failed), then, for a dataset with parts, the parts (`parts`, nil: none). Identified `ident`: its page registers it as a
/// group, so the pill is the group's summary (say:ofGroup:, markGroup:...) and a link to it brings it into view.
NSStackView *downloadRow(NSString *ident, NSString *name, NSString *purpose, NSString *details, NSArray<NSButton *> *actions,
                         NSTextField *status, NSView *parts);
NSBox *settingsRule();  // a hairline between a page's sections
/// A group's rows with a hairline between each two (the Settings plan's section 5: an inset card of rows), for sectionGroup's views.
NSArray<NSView *> *withRules(NSArray<NSView *> *rows);
using ui::wrapping;  // UI/Controls.h
NSView *explainedLabel(NSTextField *t, NSString *details, NSString *about = nil);  // about: what the i explains, by name
NSView *explained(NSString *text, NSString *details);
ADIFSettingsCard *areaCard(NSString *name, NSString *status, BOOL positive, NSString *summary, NSString *details,
                           NSString *footnote, NSView *graphic, NSButton *remove);

// Pages/AccountsPage.mm
NSString *accountKey(const std::string &integration, NSString *label);
NSString *accountIdentifier(const std::string &integration, NSString *label);
NSString *capabilityTitle(ai::Capability c);
NSString *capabilityUse(const Integration &in, ai::Capability c);
ADIFCapabilityPill *capabilityPill(const Integration &in, ai::Capability c);
BOOL canTest(const Integration &in);
std::vector<ai::Account> accountsOf(const Integration &in);
std::string lookupKey();
NSStackView *cardList(NSString *identifier);
ADIFCardColumn *reorderableList(NSString *identifier);

// Pages/SpotSourcesPage.mm
ADIFCapabilityPill *sourcePill(NSString *title, NSString *symbol, NSString *ident);

// Cards/AccountCard.mm
NSTextField *cardHeading(NSString *title);
/// A card's disclosure triangle (HIG, Disclosure controls): AppKit's own (the disclosure bezel, push on push off), for the leading edge
/// of the card's heading, pointing inward while the card is closed and down while it is open (setDisclosed). VoiceOver hears a disclosure
/// triangle, collapsed or expanded, named `name` (the card's). Not a Tab stop: the card's heading takes the keyboard for it (Space,
/// Return, Right and Left Arrow: ADIFCardLiftHeader).
NSButton *disclosureButton(id target, SEL action, NSString *name);
void setDisclosed(NSButton *disclosure, BOOL open);

}  // namespace settingsinternal
