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
bool isToggleName(NSView *view);  // a toggle row's name: a setting's name, which search reads however it wraps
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
