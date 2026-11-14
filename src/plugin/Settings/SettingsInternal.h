// What the files of Settings share, kept from the host (SettingsPanel.h): the panel's state, the methods one file calls in
// another, and the helpers they use.
#pragma once

#import "SettingsPanel.h"
#import "Settings/Cards/SettingsCards.h"

#import "Integrations.h"
#import "TqslCertificate.h"

#include <string>
#include <vector>

namespace ai = adif::integrations;
using integrations::Integration;
using integrations::Scope;

@class ADIFNodeForm;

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
    NSStackView *_accountList;                                          // the account cards, in their order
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
    // An account card being dragged: its picture above the list, where it was grabbed, and whether it was open.
    NSView<ADIFDraggableCard> *_dragCard;  // the card being dragged: an account's or a spot source's
    ADIFDragGhost *_dragGhost;
    NSPoint _dragGrab;
    BOOL _dragWasExpanded;
    // Profiles: a card for each station profile.
    NSStackView *_profileList;
    NSMutableArray<ADIFProfileCard *> *_profileCards;
    NSTextField *_profilesEmpty, *_profilesStatus;
    id _accountsObserver;
    NSTextField *_countryStatus;
    NSButton *_countryUpdate, *_lotwUpdate;
    NSTextField *_lotwStatus, *_iotaStatus, *_potaStatus;
    NSButton *_iotaUpdate, *_potaUpdate;
    BOOL _countryBusy, _lotwBusy, _iotaBusy, _potaBusy;  // a download started here, until its result comes back
    NSString *_outlinesBusy;                             // the POTA location whose outlines are downloading
    NSSwitch *_checkOnOpen;
    NSTextField *_detailWhat;                            // what the detail level chosen holds
    NSArray<NSString *> *_detailWhats;                   // each level's, from Basic
    NSTextField *_welcome, *_stationCall, *_stationGrid, *_logsFolder, *_stationStatus;
    NSArray<NSSwitch *> *_editorBoxes;
    NSSwitch *_adxSwitch;
    NSStackView *_adxGroup;
    NSSwitch *_offline;
    NSPopUpButton *_language;
    NSPopUpButton *_adifVersion;
    NSStackView *_spotsView;
    NSSwitch *_spotsSpothole, *_spotsPsk, *_spotsClubsota, *_spotsHrdlog;  // the sources' switches (the nodes' are below)
    NSMutableDictionary<NSString *, NSSwitch *> *_spotsNodeSwitches;    // each node's, by its id
    NSStackView *_spotsCards;                                       // a card a source, rebuilt by rebuildSpotCards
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
    NSComboBox *_outlinesLocation;
    NSButton *_outlinesDownload;
    NSSwitch *_outlinesOn;
    NSStackView *_outlinesCards;  // a card for each location downloaded
    NSTextField *_outlinesNone, *_outlinesStatus, *_outlinesSummary;
    NSTextField *_spotsPskCall;
    id _spotsObserver;
    NSStackView *_appsView, *_appsCards;                                      // Applications: its group, its cards
    NSMutableDictionary<NSString *, ADIFSourceCard *> *_appCards;              // by key, "app.<id>"
    NSMutableDictionary<NSString *, NSArray<ADIFCapabilityPill *> *> *_appPills;
    NSMutableDictionary<NSString *, NSDictionary<NSString *, NSControl *> *> *_appFields;  // each card's fields, by instance id
    NSButton *_appsAdd, *_appsRemote, *_appsFollow;
    NSWindow *_appsAddSheet;                                                  // Add Application
    id _appsObserver, _appsRadioObserver;
    NSSwitch *_night, *_recordPanel;                // Preferences' Night Mode; Editor's Record Panel
    id _nightObserver, _shortcutsObserver;
    NSTableView *_shortcutsTable;                    // Preferences → Keyboard Shortcuts
    id _shortcutRows;                                // its rows (ADIFShortcutRows)
    NSTextField *_shortcutsStatus;
    NSWindow *_shortcutSheet;                        // Add or Change a shortcut
    NSPopUpButton *_shortcutCommand;                 // Add: the command
    NSTextField *_shortcutKeys, *_shortcutProblem;
    NSButton *_shortcutSet;
    NSString *_shortcutEditing;                      // Change: the command's id
    NSString *_shortcutPendingKey;
    NSEventModifierFlags _shortcutPendingModifiers;
    NSStackView *_dbBooks, *_dbCards;                          // Database: the logbooks' cards; Recorded Spots and Backup & Restore
    NSMutableDictionary<NSString *, ADIFSourceCard *> *_dbBookCards;
    NSMutableDictionary<NSString *, NSTextField *> *_dbBookNames;
    NSButton *_dbAdd;
    NSStackView *_dbDataGroup;
    NSSwitch *_dbSpotsSwitch, *_dbAutoBackup;
    NSPopUpButton *_dbKeep;
    NSTextField *_dbProblem, *_dbFile;
    ADIFSourceCard *_dbSpotsCard, *_dbBackupCard;
    id _dbObserver;
    NSStackView *_syncView, *_syncCards;                       // Sync: the pipelines' cards
    NSMutableDictionary<NSString *, ADIFSourceCard *> *_syncCardsByKey;  // "sync.<id>"
    NSMutableDictionary<NSString *, NSString *> *_syncLogs;    // each pipeline's log as chosen, until Save
    NSButton *_syncStart, *_syncAuto, *_syncAdd;
    NSTextField *_syncState;
    NSArray *_syncObserver;
    NSStackView *_stationProfileRow;  // Your Station: the profile in use
    NSSwitch *_slowNetwork;
    NSTextField *_adifUpdate;  // ADIF Version: what is known of newer versions
    NSButton *_adifWeekly, *_adifCheck;
    id _adifUpdateObserver;
    id _stationProfileObserver;
    NSPopUpButton *_detailRegion;
    NSStackView *_detailRegionCards, *_outlinesGroup, *_adifVersionGroup;  // the region cards; the POTA outlines and ADIF version cards
    NSSegmentedControl *_detailLevel;
    NSArray<NSNumber *> *_detailZooms;  // each segment's zoom, Basic first
    NSButton *_detailCheck, *_detailDownload, *_detailStop;
    NSTextField *_detailStatus, *_detailNone;
}
// The core's (SettingsPanel.mm), which the pages use.
- (void)selectCategory:(NSString *)key;
- (void)summarize;
- (NSSwitch *)toggleWithAction:(SEL)action;
@end

@interface ADIFSettingsPanel (SettingsInternal)
// Accounts: the cards' actions, and dragging one into place (points in the list's coordinates).
- (NSStackView *)listForCard:(NSView *)card;
- (void)beginDragOf:(NSView<ADIFDraggableCard> *)card at:(NSPoint)point;
- (void)dragOf:(NSView<ADIFDraggableCard> *)card to:(NSPoint)point event:(NSEvent *)event;
- (void)endDragOf:(NSView<ADIFDraggableCard> *)card;
- (void)moveCard:(NSView<ADIFDraggableCard> *)card by:(NSInteger)steps;
- (void)accountCard:(ADIFAccountCard *)card beginDragAt:(NSPoint)point;
- (void)accountCard:(ADIFAccountCard *)card dragTo:(NSPoint)point event:(NSEvent *)event;
- (void)accountCardEndDrag:(ADIFAccountCard *)card;
- (void)accountCard:(ADIFAccountCard *)card movedBy:(NSInteger)steps;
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
- (NSStackView *)editorSection;
- (NSStackView *)languageSection;
- (NSStackView *)offlineSection;
- (NSStackView *)slowNetworkSection;
- (NSStackView *)nightSection;
- (NSStackView *)keyboardSection;
- (NSStackView *)countrySection;
- (NSStackView *)lotwSection;
- (NSStackView *)potaSection;
- (NSStackView *)iotaSection;
- (NSStackView *)mapDetailSection;
- (NSStackView *)spotsSection;
- (NSStackView *)applicationsSection;
- (NSStackView *)syncSection;
- (NSStackView *)databaseSection;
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
- (void)rebuildSyncCards;
- (void)fillSyncStatus;
@end

namespace settingsinternal {

// SettingsPanel.mm: a category's symbol, and the rows, sections and cards the pages are made of.
NSImage *settingsGlyph(NSString *symbol, NSColor *colour, CGFloat pointSize);
NSStackView *sectionGroup(NSString *title, NSString *symbol, NSArray<NSView *> *views, NSString *identifier, BOOL card, NSView *control);
NSStackView *sectionStack(NSString *title, NSString *symbol, NSArray<NSView *> *views, NSString *identifier);
NSString *colon(NSString *label);
NSStackView *field(NSString *label, NSView *control);
NSStackView *toggleRow(NSString *label, NSSwitch *toggle);
NSTextField *wrapping(NSString *text, CGFloat size, NSColor *color);
NSView *explainedLabel(NSTextField *t, NSString *details);
NSView *explained(NSString *text, NSString *details);
ADIFSettingsCard *areaCard(NSString *name, NSString *status, BOOL positive, NSString *summary, NSString *details,
                           NSString *footnote, NSView *graphic, NSButton *remove);

// Cards/SettingsCard.mm
void animate(NSView *view, NSTimeInterval duration, void (^changes)(void), void (^done)(void));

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

// Pages/SpotSourcesPage.mm
ADIFCapabilityPill *sourcePill(NSString *title, NSString *symbol, NSString *ident);

// Cards/AccountCard.mm
NSTextField *cardHeading(NSString *title);
NSButton *chevronButton(id target, SEL action);
void setChevron(NSButton *chevron, BOOL expanded);

}  // namespace settingsinternal
