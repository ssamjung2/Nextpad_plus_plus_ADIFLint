// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The QSO panel's view ("New QSO" in the code, after its command): the fields in groups (adif_qsoform.h), some folded to a line, the
// station and Look up rows, the line under the call, the spot boxes, the line over Log QSO, and the buttons. AppKit only, as the Record Panel is: New QSO (NewQso.mm) gives it the rows,
// checks the values whenever they change, and appends the record when Log QSO is pressed.
//
// Hosting:      a panel of the console (Windowing/Panels.h, id newqso); its own window a normal window (HostKind::Window): its
//               fields are typed in. Shown, hidden and asked through its host (Windowing/PanelHost.h), never its window.
// Identifiers:  its views qso.* and newqso.note.
// See:          docs/reference/qso-panel.md, "Logging a contact".
#pragma once

#import <Cocoa/Cocoa.h>

#import "UI/Controls.h"

#include <set>
#include <string>
#include <utility>
#include <vector>

/// A row of the panel: a field New QSO asks for.
struct ADIFQsoRow {
    std::string name;                  ///< The field's name, in upper case.
    std::string value;                 ///< Its value at first.
    std::string description;           ///< The label's and the field's tooltip.
    std::vector<std::string> choices;  ///< The values a list offers (empty: free text).
    bool required = false;             ///< The field's placeholder says it is required.
    ADIFSuggestBlock suggest = nil;    ///< The values to offer as you type (a search), in place of `choices`.
};

@interface ADIFQsoPanel : NSObject <NSWindowDelegate, NSTextFieldDelegate, NSComboBoxDelegate>

/// Its own window, a normal window, made with the panel. In the console its content shows in a frame, and this window stays hidden.
@property(nonatomic, readonly) NSWindow *window;
/// Called when a value is edited (typed, chosen from a list, a note appended) or the current-time box changes.
@property(nonatomic, copy) void (^onChange)(void);
/// Called when Log QSO is pressed, after the field being edited is committed and, with the current time, the time put in.
@property(nonatomic, copy) void (^onLog)(void);
/// Called when Fields... is pressed.
@property(nonatomic, copy) void (^onCustomize)(void);
/// Called when Spots... is pressed.
@property(nonatomic, copy) void (^onSpots)(void);
/// Called when Contest... is pressed.
@property(nonatomic, copy) void (^onContest)(void);
/// Where Look up looks the call up as you type: 0 off, 1 country data (offline), 2 QRZ.com, 3 HamQTH; another value is set as 0.
@property(nonatomic) NSInteger lookupSource;
/// Orders Look up's callbooks as Accounts lists them (2 QRZ.com, 3 HamQTH; a list of any other length keeps QRZ.com first), and
/// marks the default, which Look up starts with, "(default)" (-1 for none).
- (void)setLookupOrder:(NSArray<NSNumber *> *)sources default:(NSInteger)defaultSource;
/// Called with the source chosen in Look up's popup (0 to 3).
@property(nonatomic, copy) void (^onLookupChanged)(NSInteger source);
/// Called with the source shown when Look up's Edit Settings is chosen; the popup goes back to that source.
@property(nonatomic, copy) void (^onEditLookupSettings)(NSInteger source);
/// Called with the Station popup's choice: 0 the log's own station fields (From the log), then the profiles; -1 for Edit Profiles...
@property(nonatomic, copy) void (^onStationChosen)(NSInteger index);
/// Fills the Station popup (From the log, the profiles' names, Edit Profiles...) and chooses `index` (0 when out of range).
- (void)setStations:(NSArray<NSString *> *)names selected:(NSInteger)index;
/// Beside the Station popup: what the station writes, its key fields ("KW9D · EN52wa · 5 W · KX2"), whole in its tooltip.
- (void)setStationSummary:(NSString *)text;
/// Spot when logging: the station worked, on the DX cluster. The box stays as it is left; onSpotChanged when it changes.
@property(nonatomic) BOOL spotCluster;
/// Spot when logging: yourself, on pota.app.
@property(nonatomic) BOOL spotPota;
/// Spot when logging: yourself, on ClubsOTA (its box shows while the account is set up and on).
@property(nonatomic) BOOL spotClubsota;
/// Spot when logging: your frequency, on HRDLog.net On Air (its box shows while the account is set up and on).
@property(nonatomic) BOOL spotHrdlog;
/// Spot when logging: the QSO, on OpenHamClock's map (its box shows while the account is set up and on).
@property(nonatomic) BOOL spotOpenHamClock;
/// Called when a spot box is ticked or unticked.
@property(nonatomic, copy) void (^onSpotChanged)(void);
/// Whether the DX cluster's and pota.app's boxes can spot now, and what their tooltips say. A box that can't stays editable.
- (void)setSpotReady:(BOOL)cluster clusterTip:(NSString *)clusterTip pota:(BOOL)pota potaTip:(NSString *)potaTip;
/// ClubsOTA's box: shown while its account is set up and on, whether it can spot now, and its tooltip.
- (void)setSpotClubsotaShown:(BOOL)shown ready:(BOOL)ready tip:(NSString *)tip;
/// HRDLog.net On Air's box: shown while its account is set up and on, whether it can spot now, and its tooltip.
- (void)setSpotHrdlogShown:(BOOL)shown ready:(BOOL)ready tip:(NSString *)tip;
/// OpenHamClock's box: shown while its account is set up and on, whether it can spot now, and its tooltip.
- (void)setSpotOpenHamClockShown:(BOOL)shown ready:(BOOL)ready tip:(NSString *)tip;
/// Whether the DX cluster's box can spot now, as setSpotReady:... last said.
@property(nonatomic, readonly) BOOL spotClusterReady;
/// Whether pota.app's box can spot now, as setSpotReady:... last said.
@property(nonatomic, readonly) BOOL spotPotaReady;
/// Whether ClubsOTA's box can spot now, as setSpotClubsotaShown:... last said.
@property(nonatomic, readonly) BOOL spotClubsotaReady;
/// Whether HRDLog.net On Air's box can spot now, as setSpotHrdlogShown:... last said.
@property(nonatomic, readonly) BOOL spotHrdlogReady;
/// Whether OpenHamClock's box can spot now, as setSpotOpenHamClockShown:... last said.
@property(nonatomic, readonly) BOOL spotOpenHamClockReady;
/// What spotting the last QSO did, under the spot boxes; "" or nil hides the line.
- (void)setSpotStatus:(NSString *)text;
/// The current-time box is ticked: QSO_DATE and TIME_ON are the current UTC time, ticking each second and not editable, and are put
/// in again as Log QSO is pressed.
@property(nonatomic, readonly) BOOL useCurrentTime;
/// TIME_ON's digits when the current time fills it: 4 (HHMM), else 6 (HHMMSS).
@property(nonatomic) NSInteger timeDigits;

/// Replaces the rows, in order, and fits the window's height to them, keeping any width it was given.
- (void)setRows:(const std::vector<ADIFQsoRow> &)rows;
/// Each row's field name and value as typed (untrimmed), in row order.
- (std::vector<std::pair<std::string, std::string>>)values;
/// A field's value as typed; "" when no row asks for it.
- (std::string)valueForField:(const std::string &)name;
/// Sets a field's value; nothing when no row asks for it. Calls no onChange.
- (void)setValue:(const std::string &)value forField:(const std::string &)name;
/// Replaces the values a field's list offers, keeping what is typed; only for a row with a list.
- (void)setChoices:(const std::vector<std::string> &)choices forField:(const std::string &)name;
/// A running contest's exchange, for the next setRows: these fields are with the contact's, whatever they are.
- (void)setExchange:(const std::vector<std::string> &)fields;
/// The folded groups left open: "station", "lookup", "status". A group also opens while a field in it has a problem.
@property(nonatomic) std::set<std::string> openFolds;
/// Called when a group is folded or unfolded by its triangle.
@property(nonatomic, copy) void (^onFoldsChanged)(void);
/// The line under the call: a duplicate, or what the contact is new for, with its SF Symbol (nil none) and colour (nil dimmed); ""
/// empties it.
- (void)setVerdict:(const std::string &)text symbol:(NSString *)symbol colour:(NSColor *)colour;
/// Each row's status, in row order: its severity (-1 none, 0 note, 1 warning, 2 error) and message. A warning or an error edges its
/// field in its colour; the message is in its tooltip.
- (void)setRowStatus:(const std::vector<std::pair<int, std::string>> &)status;
/// The line over Log QSO, in its severity's colour (-1 plain, dimmed; 3 fine). `text` is translated when the language's table has it.
- (void)setSummary:(const std::string &)text severity:(int)severity;
/// Says the summary line to VoiceOver: Log QSO's result or refusal, which a beep alone doesn't say.
- (void)announceSummary;
/// The line at the top: "Logging to: " and `documentName` (New QSO's line: the document, then the activation's or contest's state).
- (void)setTarget:(const std::string &)documentName;
/// Editing a logged QSO (Edit in QSO Panel): `heading` in place of the line at the top, Log QSO named Save Changes (onLog still),
/// Cancel beside it (`qso.edit.cancel`, Esc), and the clock off, so the date and time are the QSO's; nil ends it, the clock as it was.
- (void)setEditing:(NSString *)heading;
/// Whether a logged QSO is being edited (setEditing:).
@property(nonatomic, readonly) BOOL editing;
/// Called when Cancel is pressed while editing.
@property(nonatomic, copy) void (^onCancelEdit)(void);
/// The note under the rows, such as the station fields written without being shown; nil clears it.
- (void)setNote:(NSString *)note;
/// What the lookup says. Its facts ([name, fact] or [name, fact, more for its tooltip]) show in QSO Details: while there are some and
/// QSO Details is closed, View Contact Details shows here. Its message (a callbook's notice or error; nil none) shows under Look up
/// in its severity's colour.
- (void)setLookupFacts:(NSArray<NSArray<NSString *> *> *)facts message:(NSString *)message severity:(int)severity;
/// Whether a row asks for the field.
- (BOOL)hasField:(const std::string &)name;
/// Puts `text` after the field's value ("; " between) and the keyboard in the field, its caret at the end, to finish; then
/// onChange. Nothing when no row asks for the field.
- (void)appendText:(const std::string &)text toField:(const std::string &)name;
/// Puts the current UTC date and time in QSO_DATE and TIME_ON (with timeDigits digits).
- (void)refreshTime;
/// Puts the keyboard in the field, through its host: in the console, in the console's window.
- (void)focusField:(const std::string &)name;
/// The keyboard where it last was in the panel, a field's text selected as it was; NO when it was nowhere.
- (BOOL)focusAgain;
/// Whether its window is on screen, or its frame in the console shows.
@property(nonatomic, readonly) BOOL shown;
/// Put away by the one window, going to a view or a layout without it (Windowing/PanelHost.h): what is typed is still wanted.
@property(nonatomic, readonly) BOOL putAway;
/// Shows it through its host, in its window or its frame in the console; the clock ticks while the current time is used.
- (void)show;
/// Closes its window, or in the console its frame; its clock stops.
- (void)hide;

@end
