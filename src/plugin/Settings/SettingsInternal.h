// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// What the files of Settings share: the rows, groups and cards the pages are made of (SettingsPage.mm), the helpers the Accounts and
// Spot Sources pages and the account card define for the others, and the views they all use.
//
// See: docs/design/ADIF-Lint-Settings-Redesign-Plan.md, section 5 (rows and cards).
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

/// The catalog's types (adif_integrations.h), as the pages name them.
namespace ai = adif::integrations;
/// An integration of the catalog, as the services know it (Services/Integrations.h).
using integrations::Integration;
/// Whether an integration's accounts are set up in Settings' Accounts, or never offered (only read).
using integrations::Scope;

/// A page's document and a section panel's: flipped, so the sections start at the top of the scroll view.
@interface ADIFSettingsDocument : NSView
@end

/// A Remove button that knows which downloaded area (a POTA location, a Map region) its card is for.
@interface ADIFAreaButton : NSButton
/// The area its card shows: a POTA location's name; nil where the button's action knows it (a Map region's).
@property(nonatomic, copy) NSString *area;
@end

/// A setting's row (the Settings plan's section 5), as settingRow makes it: its name, its note under the name, its controls at the
/// trailing edge. Its views are its own arranged views: the name's column (the name, or the name and its i, then the note), then each
/// control.
@interface ADIFSettingRow : NSStackView
/// Its name: 13 pt, medium.
@property(nonatomic, readonly) NSTextField *name;
/// Its note: 12 pt, secondary; hidden while it has nothing to say.
@property(nonatomic, readonly) NSTextField *note;
/// Its controls, in the order given, at the trailing edge.
@property(nonatomic, readonly) NSArray<NSView *> *controls;
/// NO while its controls can't be used (setAvailable:reason:).
@property(nonatomic, readonly) BOOL available;
/// Why not, while it isn't available; nil otherwise.
@property(nonatomic, readonly, copy) NSString *reason;
/// Its group says its reason once, under the group, for the rows of it that share the reason (ADIFSettingsGroup): its note says what
/// it says otherwise (dimmed), the reason on its tooltip. Its group sets it.
@property(nonatomic) BOOL reasonSaidByGroup;
/// What its note says (nil or empty: none), shown while the row is available.
- (void)setNoteText:(NSString *)text;
/// Settings' rule for a row that can't be used now: its controls disabled, its name and note dimmed, and its note saying why
/// (`reason`, in the language shown) in place of what it says otherwise, the row's tooltip too; where other rows of its group can't be
/// used for the same reason, the group says it once instead, under the group (its tooltip still says it). Available again, its note
/// says what it says otherwise.
- (void)setAvailable:(BOOL)available reason:(NSString *)reason;
@end

/// A group of settings, as sectionGroup makes it: its heading, then its views (in a card or flat), then a line under them that says
/// once each reason two or more of its dimmed rows share, a line each (the line's identifier: the group's, then ".reason"); hidden
/// while none do.
@interface ADIFSettingsGroup : NSStackView
/// The line under its views that says the reasons its rows share.
@property(nonatomic, readonly) NSTextField *reasonNote;
/// Its rows' reasons looked at again (each row calls it when it is dimmed or not): a shared one said once under it, another by its row.
- (void)sayReasons;
@end

namespace settingsinternal {

/// A category's symbol (UI/Pills.h).
using ui::settingsGlyph;
/// A group of a page (an ADIFSettingsGroup, identified `identifier`): its heading (`symbol`, `title`, translated here, a status pill at
/// its trailing end for the page to fill, then `control`, a button such as Add..., when given), then `views`, in a rounded card when
/// `card` is YES, else flat. A push button among the views sits in a row of its own at the trailing edge. A card holding one row named
/// as the card shows no heading. The page registers it (registerGroup:).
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
/// A hairline between a page's sections (the system separator).
NSBox *settingsRule();
/// A group's rows with a hairline between each two (the Settings plan's section 5: an inset card of rows), for sectionGroup's views.
NSArray<NSView *> *withRules(NSArray<NSView *> *rows);
/// A wrapping label (UI/Controls.h).
using ui::wrapping;
/// `t` with an i beside it that shows `details` (credits, licence, sources, instructions); `t` alone when there are none. `about`
/// names what the i explains for VoiceOver; nil: the group's title (sectionGroup).
NSView *explainedLabel(NSTextField *t, NSString *details, NSString *about = nil);
/// A card's explanation: `text`, small and secondary, with an i beside it for `details` (explainedLabel).
NSView *explained(NSString *text, NSString *details);
/// A downloaded area as a card (Reference Data's park outlines and Map detail regions): its name and status pill (green when
/// `positive`), its summary, an i for `details` when given, and a footnote along the bottom with `remove` at the trailing end. A
/// graphic, when given, sits at the leading edge, centred on the card's height. Any of the texts may be nil.
ADIFSettingsCard *areaCard(NSString *name, NSString *status, BOOL positive, NSString *summary, NSString *details,
                           NSString *footnote, NSView *graphic, NSButton *remove);

/// A capability's title (Lookup, Upload, ...), in the language shown (Pages/AccountsPage.mm).
NSString *capabilityTitle(ai::Capability c);
/// What ADIF Lint does with the service for a capability: the catalog's note, else the capability's sentence naming the service.
NSString *capabilityUse(const Integration &in, ai::Capability c);
/// A capability's pill for an account's card: its title and symbol, what it does as its tooltip, identified
/// account.capability.<name>; its state is the card's to set.
ADIFCapabilityPill *capabilityPill(const Integration &in, ai::Capability c);
/// Whether Test Sign-In is offered: the catalog says the service has a sign-in test, and its provider can run it.
BOOL canTest(const Integration &in);
/// The accounts set up for one integration, in order, as the status snapshot saw them (no Keychain read).
std::vector<ai::Account> accountsOf(const Integration &in);
/// A plain vertical list of cards, identified `identifier`, laid out as the reorderable ones are but with no order to set.
NSStackView *cardList(NSString *identifier);
/// A list whose cards are dragged, or moved by keys, menu and VoiceOver, into place (Accounts, Spot Sources, Applications): a card
/// column with the gap look, identified `identifier`.
ADIFCardColumn *reorderableList(NSString *identifier);

/// A pill of what a spot source does (Pages/SpotSourcesPage.mm): `title` translated here, its symbol and identifier; its state and
/// tooltip are its page's to set.
ADIFCapabilityPill *sourcePill(NSString *title, NSString *symbol, NSString *ident);

/// A section's name inside a card (Station, Station Facts, LoTW Uploads...), translated here and identified
/// profile.heading.<title> (Cards/AccountCard.mm).
NSTextField *cardHeading(NSString *title);
/// A card's disclosure triangle (HIG, Disclosure controls): AppKit's own (the disclosure bezel, push on push off), for the leading edge
/// of the card's heading, pointing inward while the card is closed and down while it is open (setDisclosed). VoiceOver hears a disclosure
/// triangle, collapsed or expanded, named `name` (the card's). Not a Tab stop: the card's heading takes the keyboard for it (Space,
/// Return, Right and Left Arrow: ADIFCardLiftHeader).
NSButton *disclosureButton(id target, SEL action, NSString *name);
/// A disclosure triangle pointed down (`open`) or inward, as its card is.
void setDisclosed(NSButton *disclosure, BOOL open);

}  // namespace settingsinternal
