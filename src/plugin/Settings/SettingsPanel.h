// ADIF Lint Settings: a persistent category sidebar, searchable settings, and
// dedicated Station, Profiles, Editor, Accounts, Data, POTA, Map, Spot Sources and Application pages.
// Accounts and TQSL's password come from the integration catalog and are kept by Integrations.h
// (ADIFLint-integrations.json, credentials in the macOS Keychain); station profiles by Station.h.
// AppKit and Foundation only.
#pragma once

#import <Cocoa/Cocoa.h>

@interface ADIFSettingsPanel : NSObject

@property(nonatomic, readonly) NSView *view;  // the category sidebar and the selected settings page
// The search field: the window's title bar holds it (ADIFLint.mm), and it finds settings and navigates to them.
@property(nonatomic, readonly) NSSearchField *searchField;
// A credential was saved or removed for this source (an ADIFSource, Lookup.h).
@property(nonatomic, copy) void (^onChanged)(NSInteger source);
// The accounts' list, its order or their on/off switches changed; lookupDefaultChanged when that moved the account Look up
// uses (the first callbook account that is on).
@property(nonatomic, copy) void (^onAccountsChanged)(BOOL lookupDefaultChanged);

// The country data section: Update downloads AD1C's newest country file.
@property(nonatomic, copy) void (^onCountryUpdate)(void);

// LoTW Users: show who uploads to LoTW (a checkbox), Update, and a status line.
@property(nonatomic, copy) void (^onLotwUsersUpdate)(void);

// IOTA Groups: Download fetches IOTA's group list for the Map's IOTA overlay, and a status line.
@property(nonatomic, copy) void (^onIotaUpdate)(void);

// POTA Parks: Download fetches POTA's park list for the Map's POTA overlay, and a status line.
@property(nonatomic, copy) void (^onPotaUpdate)(void);

// Your station: the callsign and grid New QSO and the exports use when a log has none,
// and the folder of logs Worked Before searches.
@property(nonatomic, copy) void (^onStationSave)(NSString *call, NSString *grid);
@property(nonatomic, copy) void (^onChooseLogsFolder)(void);
@property(nonatomic, copy) void (^onStationProfiles)(void);  // Station Profiles... pressed (Your Station may be in a panel of its own)

// Editor options, by index: 0 validate while typing, 1 colour, 2 autocomplete, 3 count characters, 4 ADX files, 5 check the
// log when a file opens, 6 the Record Panel shown.
@property(nonatomic, copy) void (^onEditorOption)(NSInteger option, BOOL on);

// Map Detail (MapDetail.h): a region and how much detail, Check Size, Download and Stop; what
// is downloaded, with Remove. Choices are [id, title]; levels are [zoom, title, word, what], from the most detail down.
@property(nonatomic, copy) void (^onMapDetailCheck)(NSString *choice, NSInteger zoom);
@property(nonatomic, copy) void (^onMapDetailDownload)(void);
@property(nonatomic, copy) void (^onMapDetailStop)(void);
@property(nonatomic, copy) void (^onMapDetailRemove)(NSString *path);

// Language: "" for Nextpad++'s, else a code from ADIFLanguages() (L10n.h).
@property(nonatomic, copy) void (^onLanguageChosen)(NSString *code);
// The ADIF version chosen: its name ("3.0.9"), or "" for the newest.
@property(nonatomic, copy) void (^onAdifVersion)(NSString *version);

// Offline Mode: no network requests (Network.h).
@property(nonatomic, copy) void (^onOfflineToggled)(BOOL on);

- (void)showWelcome;                   // first run: a welcome, and Your Station open
@property(nonatomic, copy) void (^onShowSection)(NSString *ident);
- (void)showSource:(NSInteger)source;
- (void)showIntegration:(NSString *)integration;  // the account card of a catalog id, as showSource does for a source  // navigates to that setting and focuses its first field (-3: country data, -4: spots)
- (void)openGroup:(NSString *)ident;   // navigates to the category containing "settings.station", "settings.accounts"...
- (void)refresh;                       // reload what is saved

@end

// Each page's own, in its file (Settings/Pages/<Name>Page.mm, Settings/SettingsSections.mm).
@interface ADIFSettingsPanel (QsoDataPage)
- (void)setCountryStatus:(NSString *)text ok:(BOOL)ok;
- (void)setLotwUsersStatus:(NSString *)text ok:(BOOL)ok;
- (void)setIotaStatus:(NSString *)text ok:(BOOL)ok;
@end

@interface ADIFSettingsPanel (PotaPage)
- (void)setPotaStatus:(NSString *)text ok:(BOOL)ok;
@end

@interface ADIFSettingsPanel (StationPage)
- (void)setStationCall:(NSString *)call grid:(NSString *)grid logsFolder:(NSString *)folder;
- (void)setStationStatus:(NSString *)text ok:(BOOL)ok;
@end

@interface ADIFSettingsPanel (EditorPage)
- (void)setEditorValidate:(BOOL)validate colour:(BOOL)colour autocomplete:(BOOL)autocomplete characters:(BOOL)characters;
- (void)setAdxCheck:(BOOL)on;
- (void)setCheckLogOnOpen:(BOOL)on;
- (void)setRecordPanel:(BOOL)on;  // the Record Panel shows (it can also be closed from its own close button)
- (void)setAdifVersion:(NSString *)version;
- (void)refreshAdifVersions;  // the versions the tables know now (a newer one read at run time: SpecUpdate.h)
@end

@interface ADIFSettingsPanel (MapPage)
- (void)setMapDetailChoices:(NSArray<NSArray *> *)choices
                     levels:(NSArray<NSArray *> *)levels
                  installed:(NSArray<NSArray *> *)installed;  // a card for each: [path, name, summary, footnote, outline or NSNull]
// After a check, while downloading, and when done: what to say, and which buttons work.
- (void)setMapDetailState:(NSString *)message ok:(BOOL)ok checked:(BOOL)checked busy:(BOOL)busy;
@end

@interface ADIFSettingsPanel (PreferencesPage)
- (void)setLanguage:(NSString *)code;
- (void)setOffline:(BOOL)on;
@end

@interface ADIFSettingsPanel (SettingsSections)
// A section in a panel of its own (Spot Sources, Your Station: ADIFLint.mm): its controls move
// out, in a view of their own (nil: no such section), and its place here says where they are,
// with a button (onShowSection) to show them; back here when the panel closes. `offerPanel`
// puts a button on the section's header that opens its panel.
- (NSView *)takeSection:(NSString *)ident;
- (void)returnSection:(NSString *)ident;
- (void)offerPanel:(NSString *)ident tip:(NSString *)tip;
@end

@interface ADIFSettingsPanel (ProfilesPage)
// The Profiles page, the profile named opened (nil: the list), at its Station Facts.
- (void)showProfile:(NSString *)name facts:(BOOL)facts;
@end
