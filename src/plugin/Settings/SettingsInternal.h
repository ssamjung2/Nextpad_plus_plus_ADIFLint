// What the files of Settings share, kept from the host (SettingsPanel.h): the panel's state, the methods one file calls in
// another, and the helpers they use.
#pragma once

#import "Settings/SettingsPanel.h"
#import "Settings/SettingsPage.h"
#import "Settings/Cards/SettingsCards.h"
#import "UI/Cards.h"
#import "UI/Controls.h"
#import "UI/Pills.h"

#import "Services/Integrations.h"
#import "Services/TqslCertificates.h"

#include <string>
#include <vector>

namespace ai = adif::integrations;
using integrations::Integration;
using integrations::Scope;

@class ADIFNodeForm;
@class ADIFEditorPage, ADIFPreferencesPage, ADIFQsoDataPage, ADIFPotaPage, ADIFMapPage, ADIFSyncPage;

// Flipped, so the sections start at the top of the scroll view.
@interface ADIFSettingsDocument : NSView
@end

// A Remove button that knows which downloaded area (a POTA location, a Map region) its card is for.
@interface ADIFAreaButton : NSButton
@property(nonatomic, copy) NSString *area;
@end

@interface ADIFSettingsPanel () <NSTextFieldDelegate, NSSearchFieldDelegate> {
    NSView *_view;  // the view property's: the pages use it too
    NSMutableDictionary<NSString *, NSStackView *> *_groups;
    NSMutableDictionary<NSString *, NSStackView *> *_groupBodies, *_groupHeaders;
    NSMutableDictionary<NSString *, NSTextField *> *_groupSummaries;
    NSMutableDictionary<NSString *, NSStackView *> *_taken;  // a section's controls, in their panel
    NSMutableDictionary<NSString *, NSView *> *_away;        // in its place here: where they are
    NSMutableDictionary<NSString *, NSStackView *> *_categoryPages;
    NSMutableDictionary<NSString *, NSButton *> *_categoryButtons;
    NSMutableDictionary<NSString *, NSString *> *_categoryDescriptions;
    NSArray<NSString *> *_categoryKeys;
    NSArray<NSString *> *_categoryTitles;
    NSString *_selectedCategory;
    NSSearchField *_searchField;
    NSTextField *_searchFeedback, *_categoryTitle, *_categoryDescription;
    NSImageView *_categoryIcon;
    NSArray<NSImage *> *_categoryIcons;
    NSScrollView *_settingsScroll;
    NSView *_settingsDocument;
    ADIFCardColumn *_accountList;                                       // the account cards, in their order
    NSTextField *_accountEmpty, *_accountProblem;
    NSButton *_addAccount;
    NSMutableDictionary<NSString *, ADIFAccountCard *> *_accountCards;  // the saved accounts, by integration and label
    ADIFAccountCard *_pendingAccount;                                   // an account being set up in Add Account: not saved yet
    // Add Account: a sheet with the services to choose from, then the chosen one's credentials.
    NSWindow *_addSheet;
    NSView *_addChooser, *_addForm;
    NSStackView *_addChoices, *_addFormStack;
    NSSearchField *_addSearch;
    NSTextField *_addNone;
    NSMutableArray<ADIFChoiceCard *> *_addCards;
    NSMutableArray<NSView *> *_addHeadings;  // a heading per group of services, hidden when the search leaves it empty
    BOOL _addDirect;                         // opened at one service's form (Settings opened for it): Back closes it
    // Profiles: a card for each station profile.
    NSStackView *_profileList;
    NSMutableArray<ADIFProfileCard *> *_profileCards;
    NSTextField *_profilesEmpty, *_profilesStatus;
    id _accountsObserver;
    NSTextField *_welcome, *_stationCall, *_stationGrid, *_logsFolder, *_stationStatus;
    NSStackView *_spotsView;
    NSSwitch *_spotsSpothole, *_spotsPsk, *_spotsClubsota, *_spotsHrdlog;  // the sources' switches (the nodes' are below)
    NSMutableDictionary<NSString *, NSSwitch *> *_spotsNodeSwitches;    // each node's, by its id
    ADIFCardColumn *_spotsCards;                                    // a card a source, rebuilt by rebuildSpotCards
    NSMutableDictionary<NSString *, ADIFSourceCard *> *_spotCards;   // the cards, by key
    NSButton *_spotsAdd;                                            // Add... in the heading
    NSMutableDictionary<NSString *, NSArray<ADIFCapabilityPill *> *> *_spotsPills;  // what each source does, and whether it can now
    NSButton *_spotsSpotholePrograms, *_spotsSpotholeDx, *_spotsPskSave;
    NSMutableDictionary<NSString *, ADIFNodeForm *> *_spotsNodeForms;  // each node card's form, by node id
    NSMutableDictionary<NSString *, NSButton *> *_spotsNodePost;       // each node card's "may post" box
    NSPopUpButton *_spotsClubsotaWhich;
    NSWindow *_spotsAddSheet;                                       // Add Spot Source
    ADIFNodeForm *_spotsAddForm;
    NSButton *_spotsAddPost;
    NSView *_spotsAddChooser, *_spotsAddFormView;
    NSTextField *_spotsAddProblem;
    NSTextField *_spotsEmail, *_spotsStatus;
    NSPopUpButton *_spotsPskQuery;
    NSTextField *_spotsPskArea;
    NSTextField *_spotsPskCall;
    id _spotsObserver;
    NSStackView *_appsView;                                                   // Applications: its group
    ADIFCardColumn *_appsCards;                                               // its cards
    NSMutableDictionary<NSString *, ADIFSourceCard *> *_appCards;              // by key, "app.<id>"
    NSMutableDictionary<NSString *, NSArray<ADIFCapabilityPill *> *> *_appPills;
    NSMutableDictionary<NSString *, NSDictionary<NSString *, NSControl *> *> *_appFields;  // each card's fields, by instance id
    NSButton *_appsAdd, *_appsRemote, *_appsFollow;
    NSWindow *_appsAddSheet;                                                  // Add Application
    id _appsObserver, _appsRadioObserver;
    NSStackView *_stationProfileRow;  // Your Station: the profile in use
    id _stationProfileObserver;
    NSMutableDictionary<NSString *, ADIFSettingsPage *> *_pages;  // the page table's pages that are view controllers, by key
}
// The core's (SettingsPanel.mm), which the pages use.
- (void)selectCategory:(NSString *)key;
- (void)summarize;
- (NSSwitch *)toggleWithAction:(SEL)action;
// The pages that are view controllers, for what the window and the pages ask of them.
@property(nonatomic, readonly) ADIFEditorPage *editor;
@property(nonatomic, readonly) ADIFPreferencesPage *preferences;
@property(nonatomic, readonly) ADIFQsoDataPage *qsoData;
@property(nonatomic, readonly) ADIFPotaPage *pota;
@property(nonatomic, readonly) ADIFMapPage *map;
@property(nonatomic, readonly) ADIFSyncPage *sync;
@end

@interface ADIFSettingsPanel (SettingsInternal)
// Accounts: the cards' actions, and the order one is dragged into (the pills that follow it while dragging).
- (void)refreshLookupPills;
- (void)accountCardDropped:(ADIFAccountCard *)card;
- (void)accountCardSave:(ADIFAccountCard *)card;
- (void)accountCardTest:(ADIFAccountCard *)card;
- (void)accountCardRemove:(ADIFAccountCard *)card;
- (void)accountCardCancel:(ADIFAccountCard *)card;
- (void)accountCardToggled:(ADIFAccountCard *)card on:(BOOL)on;
- (BOOL)addSheetIsDirect;
// Profiles: a card's actions.
- (void)profileCardSave:(ADIFProfileCard *)card;
- (void)profileCardRevert:(ADIFProfileCard *)card;
- (void)profileCardUse:(ADIFProfileCard *)card;
- (void)profileCardDefault:(ADIFProfileCard *)card;
- (void)profileCardDuplicate:(ADIFProfileCard *)card;
- (void)profileCardRemove:(ADIFProfileCard *)card;
- (void)profileCard:(ADIFProfileCard *)card choseCertificate:(const adif::TqslCertificate *)chosen ask:(BOOL)ask;
- (void)profileCardForgetPassphrase:(ADIFProfileCard *)card call:(NSString *)call;
// The pages' sections, which init puts on the pages.
- (NSStackView *)stationSection;
- (NSStackView *)spotsSection;
- (NSStackView *)applicationsSection;
- (NSStackView *)accountsSection;
- (NSStackView *)profilesSection;
// What one page or part asks of another.
- (void)rebuildAccounts;
- (void)beginAddSheetScope:(Scope)scope direct:(const Integration *)direct;
- (void)fitAddSheet:(CGFloat)height;
- (void)closeAddSheet:(id)sender;
- (void)rebuildProfiles;
- (void)fillSpots;
- (void)fillSpotsPills;
- (void)refreshSpotPostingPills;
- (void)spotCardsReordered;
- (void)appCardsReordered;
@end

namespace settingsinternal {

using ui::settingsGlyph;  // UI/Pills.h: a category's symbol
// SettingsPage.mm: the rows, sections and cards the pages are made of.
NSStackView *sectionGroup(NSString *title, NSString *symbol, NSArray<NSView *> *views, NSString *identifier, BOOL card, NSView *control);
NSStackView *sectionStack(NSString *title, NSString *symbol, NSArray<NSView *> *views, NSString *identifier);
NSString *colon(NSString *label);
NSStackView *field(NSString *label, NSView *control);
NSStackView *toggleRow(NSString *label, NSSwitch *toggle);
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
