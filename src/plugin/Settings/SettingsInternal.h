// What the files of Settings share: the rows, sections and cards the pages are made of, and the views they all use.
#pragma once

#import "Settings/SettingsPage.h"
#import "Settings/Cards/SettingsCards.h"
#import "UI/Cards.h"
#import "UI/Controls.h"
#import "UI/Pills.h"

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

namespace settingsinternal {

using ui::settingsGlyph;  // UI/Pills.h: a category's symbol
// SettingsPage.mm: the rows, sections and cards the pages are made of.
NSStackView *sectionGroup(NSString *title, NSString *symbol, NSArray<NSView *> *views, NSString *identifier, BOOL card, NSView *control);
NSStackView *sectionStack(NSString *title, NSString *symbol, NSArray<NSView *> *views, NSString *identifier);
NSString *colon(NSString *label);
NSStackView *field(NSString *label, NSView *control);
NSStackView *toggleRow(NSString *label, NSSwitch *toggle);
/// A setting's row as the Settings plan's section 5 draws one: its name (13 pt, medium; no colon), with `details` an i beside it, and
/// under the name a line saying what it does (`note`, 12 pt, secondary; nil: none), leading; its controls at the trailing edge, in
/// order. The row's views are its own arranged views (the name's column, then each control), so a group can take it as its heading.
NSStackView *settingRow(NSString *label, NSString *note, NSString *details, NSArray<NSView *> *controls);
/// A dataset's row on Reference Data (section 5's download card): settingRow's name, purpose and i, then a status pill (empty, for
/// the page to fill) and its actions (one shown at a time), trailing; under it, its status (what is installed, how a download goes,
/// why one failed), then, for a dataset with parts, the parts (`parts`, nil: none). Identified `ident`: its page registers it as a
/// group, so the pill is the group's summary (say:ofGroup:, markGroup:...) and a link to it brings it into view.
NSStackView *downloadRow(NSString *ident, NSString *name, NSString *purpose, NSString *details, NSArray<NSButton *> *actions,
                         NSTextField *status, NSView *parts);
NSBox *settingsRule();  // a hairline between a page's sections
using ui::wrapping;  // UI/Controls.h
NSView *explainedLabel(NSTextField *t, NSString *details);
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
NSButton *chevronButton(id target, SEL action);
void setChevron(NSButton *chevron, BOOL expanded);

}  // namespace settingsinternal
