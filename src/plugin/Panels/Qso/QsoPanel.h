// The New QSO window: one row per field, a status column, Log QSO and Close.
//
// AppKit only, like RecordPanel: New QSO (NewQso.mm) supplies the rows, checks the
// values whenever they change, and appends the record when Log QSO is pressed.
#pragma once

#import <Cocoa/Cocoa.h>

#import "UI/Controls.h"

#include <string>
#include <utility>
#include <vector>

struct ADIFQsoRow {
    std::string name;                  // upper case
    std::string value;
    std::string description;           // tooltip
    std::vector<std::string> choices;  // values to offer (empty: free text)
    bool required = false;
    ADIFSuggestBlock suggest = nil;    // values to offer as you type (a search), in place of `choices`
};

@interface ADIFQsoPanel : NSObject <NSWindowDelegate, NSTextFieldDelegate, NSComboBoxDelegate>

@property(nonatomic, readonly) NSWindow *window;  // its own, a normal window (in the Operating Console its content shows through its host)
@property(nonatomic, copy) void (^onChange)(void);  // any value edited
@property(nonatomic, copy) void (^onLog)(void);     // Log QSO pressed
@property(nonatomic, copy) void (^onCustomize)(void);  // Fields... pressed
@property(nonatomic, copy) void (^onSpots)(void);      // Spots... pressed
@property(nonatomic, copy) void (^onContest)(void);    // Contest... pressed
// Look up the call as you type: 0 off, 1 country data (offline), 2 QRZ.com, 3 HamQTH.
@property(nonatomic) NSInteger lookupSource;
// The callbooks in the order of Accounts (QRZ.com and HamQTH) and the default one, which Look up starts with (-1 for none).
- (void)setLookupOrder:(NSArray<NSNumber *> *)sources default:(NSInteger)defaultSource;
@property(nonatomic, copy) void (^onLookupChanged)(NSInteger source);
@property(nonatomic, copy) void (^onEditLookupSettings)(NSInteger source);
// The Station popup: index 0 is the log's own station fields, then the profiles,
// then "Edit Profiles..." (onStationChosen gets -1 for that).
@property(nonatomic, copy) void (^onStationChosen)(NSInteger index);
- (void)setStations:(NSArray<NSString *> *)names selected:(NSInteger)index;
// Beside the Station popup: what the station writes, its key fields ("KW9D · EN52wa · 5 W · KX2").
- (void)setStationSummary:(NSString *)text;
// Spot when logging: the station worked on the DX cluster, yourself on pota.app; and, while their accounts are set up
// and on, yourself on ClubsOTA, your frequency on HRDLog.net On Air, the QSO on OpenHamClock's map. The boxes stay as
// you leave them; onSpotChanged when one is ticked or unticked.
@property(nonatomic) BOOL spotCluster;
@property(nonatomic) BOOL spotPota;
@property(nonatomic) BOOL spotClubsota;
@property(nonatomic) BOOL spotHrdlog;
@property(nonatomic) BOOL spotOpenHamClock;
@property(nonatomic, copy) void (^onSpotChanged)(void);
// Whether each box can spot now, and what its tooltip says. Unavailable boxes remain editable.
- (void)setSpotReady:(BOOL)cluster clusterTip:(NSString *)clusterTip pota:(BOOL)pota potaTip:(NSString *)potaTip;
// The account boxes: shown (their account is set up and on), whether each can now, and its tooltip.
- (void)setSpotClubsotaShown:(BOOL)shown ready:(BOOL)ready tip:(NSString *)tip;
- (void)setSpotHrdlogShown:(BOOL)shown ready:(BOOL)ready tip:(NSString *)tip;
- (void)setSpotOpenHamClockShown:(BOOL)shown ready:(BOOL)ready tip:(NSString *)tip;
@property(nonatomic, readonly) BOOL spotClusterReady;
@property(nonatomic, readonly) BOOL spotPotaReady;
@property(nonatomic, readonly) BOOL spotClubsotaReady;
@property(nonatomic, readonly) BOOL spotHrdlogReady;
@property(nonatomic, readonly) BOOL spotOpenHamClockReady;
- (void)setSpotStatus:(NSString *)text;  // what spotting the last QSO did; "" hides the line
@property(nonatomic, readonly) BOOL useCurrentTime; // fill QSO_DATE/TIME_ON at the moment of logging
@property(nonatomic) NSInteger timeDigits;          // 4 (HHMM) or 6 (HHMMSS)

- (void)setRows:(const std::vector<ADIFQsoRow> &)rows;
- (std::vector<std::pair<std::string, std::string>>)values;  // in row order
- (std::string)valueForField:(const std::string &)name;
- (void)setValue:(const std::string &)value forField:(const std::string &)name;
- (void)setChoices:(const std::vector<std::string> &)choices forField:(const std::string &)name;
// Per row, in row order: severity (-1 none, 0 note, 1 warning, 2 error) and message.
- (void)setRowStatus:(const std::vector<std::pair<int, std::string>> &)status;
- (void)setSummary:(const std::string &)text severity:(int)severity;
- (void)announceSummary;  // the summary line said to VoiceOver: Log QSO's result or refusal, which a beep alone doesn't say
- (void)setTarget:(const std::string &)documentName;
- (void)setNote:(NSString *)note;  // e.g. station fields copied from the last record
// What the lookup says: its facts ([name, fact] or [name, fact, more for its tooltip]) are QSO
// Details' (New QSO links to it while it is closed); its message (a callbook's notice or error; nil
// none) shows here in its severity's colour.
- (void)setLookupFacts:(NSArray<NSArray<NSString *> *> *)facts message:(NSString *)message severity:(int)severity;
- (BOOL)hasField:(const std::string &)name;
// `text` after the field's value ("; " between), the field focused with its caret at the end, to finish.
- (void)appendText:(const std::string &)text toField:(const std::string &)name;
- (void)refreshTime;  // put the current UTC date and time in QSO_DATE/TIME_ON
- (void)focusField:(const std::string &)name;
// Shown, hidden and asked through its host (Windowing/PanelHost.h), not its window.
@property(nonatomic, readonly) BOOL shown;  // its window on screen, or its frame in the console showing
- (void)show;
- (void)hide;  // its window closed; in the console, its frame

@end
