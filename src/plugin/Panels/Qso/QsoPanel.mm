// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The QSO panel's view: see QsoPanel.h. Its parts: the view made (the rows' scroll view, the station and Look up rows, the spot
// boxes and the buttons, laid out), the rows and their values, the spot boxes, Look up, the station and the buttons, the time, and
// editing and showing through its host.
#import "Panels/Qso/QsoPanel.h"
#import "UI/Night.h"
#import "Windowing/PanelHost.h"
#import "Windowing/Panels.h"
#import "Foundation/L10n.h"
#import "Foundation/Strings.h"
#import "UI/Controls.h"
#import "UI/Theme.h"
#import "UI/ToolPane.h"
#import "Windowing/WindowFrames.h"
#import "Windowing/WindowHost.h"
#import "UI/WrapRow.h"
#import "Foundation/Observe.h"
#import "Foundation/Timers.h"

#include "adif_layout.h"

#include <ctime>

// Problems in their colour; plain text dimmed.
static NSColor *severityColor(int severity) { return severity < 0 ? theme::faint() : theme::severity(severity); }

// A scroll view's document view must be flipped for content to start at the top.
@interface ADIFFlippedView : NSView
@end
@implementation ADIFFlippedView
- (BOOL)isFlipped {
    return YES;
}
@end

#pragma mark - The view

@implementation ADIFQsoPanel {
    ADIFPanelHost *_host;  // its content's host, which shows, hides and asks, and has its window
    NSView *_root;         // its content: a view of its own that its host shows
    NSTextField *_target, *_summary, *_note;
    NSScrollView *_scroll;
    ADIFFlippedView *_document;
    NSGridView *_grid;
    NSLayoutConstraint *_scrollHeight;
    NSButton *_currentTime, *_log, *_close, *_fields, *_spots, *_contest;
    NSButton *_cancelEdit;              // Cancel, while a logged QSO is edited
    NSString *_targetText;              // the line at the top as setTarget: last said it (kept while editing)
    NSControlStateValue _clockWas;      // the current-time box before editing
    NSButton *_spotCluster, *_spotPota, *_spotClubsota, *_spotHrdlog, *_spotOpenHamClock;
    NSTextField *_spotStatus;
    NSGridView *_spotGrid;
    NSLayoutConstraint *_logAfterGrid, *_logAfterStatus;  // one is active: the status line shown or not
    NSGridView *_facts;  // what the lookup says of itself (found, failed); its facts are in QSO Details
    NSButton *_detailsButton;  // View Contact Details, while the lookup has facts and QSO Details is closed
    BOOL _hasFacts;
    BOOL _spotClusterReady, _spotPotaReady, _spotClubsotaReady, _spotHrdlogReady, _spotOpenHamClockReady;
    NSStackView *_lookupRow, *_stationRow;
    NSTextField *_stationSummary;
    NSPopUpButton *_lookup, *_station;
    NSInteger _lookupSource;
    NSTimer *_timer;
    std::vector<ADIFQsoRow> _rows;
    NSMutableArray<NSTextField *> *_controls;  // NSTextField or NSComboBox, per row
    NSMutableArray<NSTextField *> *_status;
}

- (instancetype)init {
    if (!(self = [super init])) return nil;
    _timeDigits = 6;
    _controls = [NSMutableArray array];
    _status = [NSMutableArray array];

    // A normal window, not a floating panel: Apple's guidelines keep typing out of panels, and a
    // window stays in sight when you switch to another app to look something up.
    NSWindow<ADIFWindowHost> *window = windowing::makeHost(adif::layout::kNewQso, windowing::HostKind::Window, NSMakeRect(0, 0, 560, 480),
                                                           NSWindowStyleMaskTitled | NSWindowStyleMaskClosable | NSWindowStyleMaskResizable |
                                                               NSWindowStyleMaskMiniaturizable,
                                                           nil, nil);  // titled by its host, from its entry
    window.tabbingMode = NSWindowTabbingModeDisallowed;
    window.delegate = self;
    window.autorecalculatesKeyViewLoop = YES;
    windowing::restoreFrame(window);  // at once, not as it shows: setRows: fits its height to the rows from this frame
    // In this window or a console frame (PanelHost.h): a view of its own, which the window has while it shows.
    NSView *root = [[NSView alloc] initWithFrame:window.contentView.frame];
    _host = windowing::hostContent(window, root);
    __weak ADIFQsoPanel *me = self;
    // Closed (its window, or its frame in the console): its clock stops.
    ui::observe(ADIFPanelClosedNotification, _host, self, ^(NSNotification *) { [me stopClock]; });
    _root = root;

    _target = [NSTextField labelWithString:@""];
    _target.textColor = theme::faint();
    _target.lineBreakMode = NSLineBreakByTruncatingMiddle;
    _target.translatesAutoresizingMaskIntoConstraints = NO;
    [_target setContentCompressionResistancePriority:NSLayoutPriorityDefaultLow
                                      forOrientation:NSLayoutConstraintOrientationHorizontal];

    _scroll = [[NSScrollView alloc] initWithFrame:NSZeroRect];
    _scroll.hasVerticalScroller = YES;
    _scroll.autohidesScrollers = YES;
    _scroll.drawsBackground = NO;
    _scroll.translatesAutoresizingMaskIntoConstraints = NO;
    _document = [[ADIFFlippedView alloc] initWithFrame:NSZeroRect];
    _document.translatesAutoresizingMaskIntoConstraints = NO;
    _scroll.documentView = _document;

    _currentTime = [NSButton checkboxWithTitle:T(@"Use the current UTC date and time when logging") target:self
                                        action:@selector(currentTimeChanged:)];
    _currentTime.state = NSControlStateValueOn;
    _currentTime.translatesAutoresizingMaskIntoConstraints = NO;

    _note = ADIFWrappingLabel();
    _note.font = theme::small();
    _note.textColor = theme::faint();
    _note.maximumNumberOfLines = 3;
    _note.identifier = @"newqso.note";
    _note.translatesAutoresizingMaskIntoConstraints = NO;

    _summary = ADIFWrappingLabel();  // as the note: wraps at the panel's width
    _summary.maximumNumberOfLines = 4;
    _summary.translatesAutoresizingMaskIntoConstraints = NO;

    _log = [NSButton buttonWithTitle:T(@"Log QSO") target:self action:@selector(logPressed:)];
    _log.keyEquivalent = @"\r";
    _close = [NSButton buttonWithTitle:T(@"Close") target:self action:@selector(closePressed:)];
    _close.keyEquivalent = @"\033";
    _host.closeButton = _close;
    _cancelEdit = [NSButton buttonWithTitle:T(@"Cancel") target:self action:@selector(cancelEditPressed:)];
    _cancelEdit.identifier = @"qso.edit.cancel";
    _cancelEdit.toolTip = T(@"Stop editing the logged QSO without changing it; what you were typing before comes back");
    _cancelEdit.hidden = YES;
    _fields = [NSButton buttonWithTitle:T(@"Fields…") target:self action:@selector(fieldsPressed:)];
    _fields.toolTip = T(@"Choose and order the fields this window asks for");
    _spots = [NSButton buttonWithTitle:T(@"Spots…") target:self action:@selector(spotsPressed:)];
    _spots.toolTip = T(@"Activators spotted now (POTA, WWFF, and GMA, WWBOTA, IOTA and more from Spothole): pick one to fill CALL, "
                     @"FREQ, MODE and their reference");
    _contest = [NSButton buttonWithTitle:T(@"Contest…") target:self action:@selector(contestPressed:)];
    _contest.toolTip = T(@"ARRL Field Day, Winter Field Day or serial numbers: the exchange to ask for, the contest's fields and "
                       @"its duplicate rule");

    _lookup = [[NSPopUpButton alloc] initWithFrame:NSZeroRect pullsDown:NO];
    // Tags: 0 off, 1 country data, 2 QRZ.com, 3 HamQTH (the callbooks follow Accounts' order: setLookupOrder:default:); 100 Edit Settings.
    [_lookup addItemsWithTitles:@[ T(@"Off"), T(@"Country data"), @"QRZ.com", @"HamQTH" ]];
    _lookup.itemArray[0].tag = 0;
    _lookup.itemArray[1].tag = 1;
    _lookup.itemArray[2].tag = 2;
    _lookup.itemArray[3].tag = 3;
    [_lookup.menu addItem:NSMenuItem.separatorItem];
    [_lookup addItemWithTitle:T(@"Edit Settings")];
    _lookup.lastItem.tag = 100;
    _lookup.target = self;
    _lookup.action = @selector(lookupChanged:);
    _lookup.toolTip = T(@"Look the call up as you type and fill the fields that are still empty: country and zones from the "
                      @"call's prefix, or name, QTH, state, grid and more from a callbook (accounts in Settings)");
    // Under the popup, what the lookup says of itself (its notice or error), in the grid's second column; its facts are in QSO
    // Details.
    _facts = [NSGridView gridViewWithNumberOfColumns:2 rows:0];
    _facts.rowSpacing = 3;
    _facts.columnSpacing = 8;
    _facts.rowAlignment = NSGridRowAlignmentFirstBaseline;
    [_facts columnAtIndex:0].xPlacement = NSGridCellPlacementTrailing;
    _facts.identifier = @"qso.facts";
    _facts.translatesAutoresizingMaskIntoConstraints = NO;
    _station = [[NSPopUpButton alloc] initWithFrame:NSZeroRect pullsDown:NO];
    _station.target = self;
    _station.action = @selector(stationChanged:);
    _station.toolTip = T(@"Your station's fields for the QSOs you log: from the log's last record, or a station profile");
    [self setStations:@[] selected:0];
    // The station first: its profile, and what it writes (your call, grid, power, rig, park).
    _stationSummary = [NSTextField labelWithString:@""];
    _stationSummary.textColor = theme::faint();
    _stationSummary.lineBreakMode = NSLineBreakByTruncatingTail;
    _stationSummary.identifier = @"qso.station.summary";
    // Cut short (its tooltip has it all) before it widens the panel: below a console frame's fit (Console.mm).
    [_stationSummary setContentCompressionResistancePriority:1 forOrientation:NSLayoutConstraintOrientationHorizontal];
    _station.identifier = @"qso.station";
    _stationRow = [NSStackView stackViewWithViews:@[ [NSTextField labelWithString:T(@"Station:")], _station, _stationSummary ]];
    _stationRow.spacing = 8;
    _stationRow.alignment = NSLayoutAttributeCenterY;
    _stationRow.translatesAutoresizingMaskIntoConstraints = NO;
    // The lookup's facts (the operator, country and zones, grid, distance, local time...) are in QSO Details.
    _detailsButton = [NSButton buttonWithTitle:T(@"View Contact Details") target:self action:@selector(showDetails:)];
    _detailsButton.bezelStyle = NSBezelStyleRounded;
    _detailsButton.controlSize = NSControlSizeSmall;
    _detailsButton.identifier = @"qso.lookup.details";
    _detailsButton.toolTip = T(@"What the lookup found (the operator, country and zones, grid, distance and bearing, local time, LoTW, worked "
                               @"before) is in QSO Details");
    _detailsButton.hidden = YES;
    _lookupRow = [NSStackView stackViewWithViews:@[ [NSTextField labelWithString:T(@"Look up:")], _lookup, _detailsButton ]];
    _lookupRow.spacing = 8;
    _lookupRow.alignment = NSLayoutAttributeCenterY;
    _lookupRow.translatesAutoresizingMaskIntoConstraints = NO;

    // Spot when logging, above the buttons: the cluster's and pota.app's boxes, then the accounts' (shown while the account is on),
    // each staying as it is left; then what the last spots did.
    _spotCluster = [NSButton checkboxWithTitle:T(@"The station, on the DX cluster") target:self action:@selector(spotChanged:)];
    _spotCluster.identifier = @"qso.spot.cluster";
    _spotPota = [NSButton checkboxWithTitle:T(@"Myself, on pota.app") target:self action:@selector(spotChanged:)];
    _spotPota.identifier = @"qso.spot.pota";
    _spotClubsota = [NSButton checkboxWithTitle:T(@"Myself, on ClubsOTA") target:self action:@selector(spotChanged:)];
    _spotClubsota.identifier = @"qso.spot.clubsota";
    _spotHrdlog = [NSButton checkboxWithTitle:T(@"My frequency, on HRDLog.net On Air") target:self action:@selector(spotChanged:)];
    _spotHrdlog.identifier = @"qso.spot.hrdlog";
    _spotOpenHamClock = [NSButton checkboxWithTitle:T(@"The QSO, on OpenHamClock's map") target:self action:@selector(spotChanged:)];
    _spotOpenHamClock.identifier = @"qso.spot.openhamclock";
    _spotGrid = [NSGridView gridViewWithViews:@[
        @[ [NSTextField labelWithString:T(@"Spot when logging:")], _spotCluster ], @[ [NSGridCell emptyContentView], _spotPota ],
        @[ [NSGridCell emptyContentView], _spotClubsota ], @[ [NSGridCell emptyContentView], _spotHrdlog ],
        @[ [NSGridCell emptyContentView], _spotOpenHamClock ]
    ]];
    for (NSInteger row = 2; row < _spotGrid.numberOfRows; ++row) [_spotGrid rowAtIndex:row].hidden = YES;  // until their account is on
    _spotGrid.rowSpacing = 4;
    _spotGrid.columnSpacing = 8;
    _spotGrid.rowAlignment = NSGridRowAlignmentFirstBaseline;
    _spotGrid.translatesAutoresizingMaskIntoConstraints = NO;
    _spotStatus = ADIFWrappingLabel();
    _spotStatus.font = theme::small();
    _spotStatus.textColor = theme::faint();
    _spotStatus.maximumNumberOfLines = 2;
    _spotStatus.cell.truncatesLastVisibleLine = YES;
    _spotStatus.identifier = @"qso.spot.status";
    _spotStatus.hidden = YES;
    _spotStatus.translatesAutoresizingMaskIntoConstraints = NO;
    [_spotStatus setContentCompressionResistancePriority:NSLayoutPriorityDefaultLow
                                          forOrientation:NSLayoutConstraintOrientationHorizontal];

    // The buttons wrap onto another line rather than leave the window when it is narrow.
    ADIFWrapRow *buttons = [ADIFWrapRow buttonRow];
    for (NSView *b in @[ _fields, _spots, _contest ]) [buttons addLeading:b];
    [buttons addLeading:_close];
    [buttons addLeading:_cancelEdit];
    [buttons addLeading:_log];
    for (NSView *v in @[ _target, _stationRow, _scroll, _currentTime, _lookupRow, _facts, _note, _summary, _spotGrid, _spotStatus, buttons ])
        [root addSubview:v];
    // The link follows QSO Details opening and closing.
    ui::observe(ADIFPanelShownNotification, nil, self, ^(NSNotification *) { [me showDetailsLink]; });
    const CGFloat m = theme::kMargin;
    _logAfterGrid = [buttons.topAnchor constraintEqualToAnchor:_spotGrid.bottomAnchor constant:8];
    _logAfterStatus = [buttons.topAnchor constraintEqualToAnchor:_spotStatus.bottomAnchor constant:8];
    // The window's spare height goes to the message under the notes, and nowhere else: the lookup's line no taller than its row
    // (with none, nothing), Look up's row and Spot when logging no taller than their controls (not a gap above Look up, or between
    // the boxes), the message the loosest.
    for (NSView *v in @[ _facts, _lookupRow, _spotGrid ]) {
        NSLayoutConstraint *tight = [v.heightAnchor constraintEqualToConstant:0];
        tight.priority = NSLayoutPriorityDefaultLow + 1;
        tight.active = YES;
    }
    [_summary setContentHuggingPriority:NSLayoutPriorityDefaultLow - 1 forOrientation:NSLayoutConstraintOrientationVertical];
    _scrollHeight = [_scroll.heightAnchor constraintEqualToConstant:300];
    _scrollHeight.priority = NSLayoutPriorityDefaultHigh - 1;
    [NSLayoutConstraint activateConstraints:@[
        [_target.topAnchor constraintEqualToAnchor:root.topAnchor constant:m],
        [_target.leadingAnchor constraintEqualToAnchor:root.leadingAnchor constant:m],
        [_target.trailingAnchor constraintEqualToAnchor:root.trailingAnchor constant:-m],
        [_stationRow.topAnchor constraintEqualToAnchor:_target.bottomAnchor constant:8],
        [_stationRow.leadingAnchor constraintEqualToAnchor:root.leadingAnchor constant:m],
        [_stationRow.trailingAnchor constraintLessThanOrEqualToAnchor:root.trailingAnchor constant:-m],
        [_scroll.topAnchor constraintEqualToAnchor:_stationRow.bottomAnchor constant:8],
        [_scroll.leadingAnchor constraintEqualToAnchor:root.leadingAnchor constant:m],
        [_scroll.trailingAnchor constraintEqualToAnchor:root.trailingAnchor constant:-m],
        _scrollHeight,
        [_scroll.heightAnchor constraintGreaterThanOrEqualToConstant:120],
        [_document.leadingAnchor constraintEqualToAnchor:_scroll.contentView.leadingAnchor],
        [_document.trailingAnchor constraintEqualToAnchor:_scroll.contentView.trailingAnchor],
        [_document.topAnchor constraintEqualToAnchor:_scroll.contentView.topAnchor],
        [_currentTime.topAnchor constraintEqualToAnchor:_scroll.bottomAnchor constant:8],
        [_currentTime.leadingAnchor constraintEqualToAnchor:root.leadingAnchor constant:m],
        [_lookupRow.topAnchor constraintEqualToAnchor:_currentTime.bottomAnchor constant:6],
        [_lookupRow.leadingAnchor constraintEqualToAnchor:root.leadingAnchor constant:m],
        [_lookupRow.trailingAnchor constraintLessThanOrEqualToAnchor:root.trailingAnchor constant:-m],
        [_facts.topAnchor constraintEqualToAnchor:_lookupRow.bottomAnchor constant:6],
        [_facts.leadingAnchor constraintEqualToAnchor:root.leadingAnchor constant:m],
        [_facts.trailingAnchor constraintLessThanOrEqualToAnchor:root.trailingAnchor constant:-m],
        [_note.topAnchor constraintEqualToAnchor:_facts.bottomAnchor constant:6],
        [_note.leadingAnchor constraintEqualToAnchor:root.leadingAnchor constant:m],
        [_note.trailingAnchor constraintEqualToAnchor:root.trailingAnchor constant:-m],
        [_summary.topAnchor constraintEqualToAnchor:_note.bottomAnchor constant:6],
        [_summary.leadingAnchor constraintEqualToAnchor:root.leadingAnchor constant:m],
        [_summary.trailingAnchor constraintEqualToAnchor:root.trailingAnchor constant:-m],
        [_summary.heightAnchor constraintGreaterThanOrEqualToConstant:34],  // room for a two-line message
        [_spotGrid.topAnchor constraintEqualToAnchor:_summary.bottomAnchor constant:6],
        [_spotGrid.leadingAnchor constraintEqualToAnchor:root.leadingAnchor constant:m],
        [_spotGrid.trailingAnchor constraintLessThanOrEqualToAnchor:root.trailingAnchor constant:-m],
        [_spotStatus.topAnchor constraintEqualToAnchor:_spotGrid.bottomAnchor constant:4],
        [_spotStatus.leadingAnchor constraintEqualToAnchor:root.leadingAnchor constant:m],
        [_spotStatus.trailingAnchor constraintEqualToAnchor:root.trailingAnchor constant:-m],
        _logAfterGrid,
        [buttons.leadingAnchor constraintEqualToAnchor:root.leadingAnchor constant:m],
        [buttons.trailingAnchor constraintEqualToAnchor:root.trailingAnchor constant:-m],
        [buttons.bottomAnchor constraintEqualToAnchor:root.bottomAnchor constant:-m],
    ]];
    return self;
}

- (NSWindow *)window {
    return _host.window;
}

- (BOOL)useCurrentTime {
    return _currentTime.state == NSControlStateValueOn;
}

#pragma mark - The rows

- (NSInteger)indexOf:(const std::string &)name {
    for (size_t i = 0; i < _rows.size(); ++i)
        if (_rows[i].name == name) return (NSInteger)i;
    return -1;
}

- (NSTextField *)makeControlForRow:(const ADIFQsoRow &)row {
    NSTextField *control;
    if (row.suggest) {
        NSComboBox *c = [[NSComboBox alloc] initWithFrame:NSZeroRect];
        c.delegate = self;
        ADIFSuggestAsYouType(c, row.suggest);
        control = c;
    } else if (!row.choices.empty()) {
        NSComboBox *c = [[NSComboBox alloc] initWithFrame:NSZeroRect];
        c.completes = YES;
        c.numberOfVisibleItems = 14;
        for (const std::string &v : row.choices) [c addItemWithObjectValue:ADIFString(v)];
        c.delegate = self;
        control = c;
    } else {
        control = [NSTextField textFieldWithString:@""];
        control.delegate = self;
    }
    control.stringValue = ADIFString(row.value);
    control.placeholderString = row.required ? T(@"required") : @"";
    control.toolTip = ADIFString(row.description);
    control.font = [NSFont monospacedSystemFontOfSize:NSFont.systemFontSize weight:NSFontWeightRegular];
    control.translatesAutoresizingMaskIntoConstraints = NO;
    [control.widthAnchor constraintGreaterThanOrEqualToConstant:190].active = YES;
    return control;
}

- (void)setRows:(const std::vector<ADIFQsoRow> &)rows {
    _rows = rows;
    [_grid removeFromSuperview];
    [_controls removeAllObjects];
    [_status removeAllObjects];
    NSMutableArray<NSArray<NSView *> *> *cells = [NSMutableArray array];
    for (const ADIFQsoRow &row : rows) {
        NSTextField *label = [NSTextField labelWithString:ADIFString(row.name)];
        label.font = [NSFont monospacedSystemFontOfSize:NSFont.smallSystemFontSize weight:NSFontWeightMedium];
        label.alignment = NSTextAlignmentRight;
        label.toolTip = ADIFString(row.description);
        NSTextField *control = [self makeControlForRow:row];
        control.accessibilityTitleUIElement = label;  // VoiceOver names the field by it
        NSTextField *status = [NSTextField labelWithString:@""];
        status.font = theme::small();
        status.lineBreakMode = NSLineBreakByTruncatingTail;
        // Cut short (its tooltip has it all), never wider than the panel: the rows' problems take the room left.
        [status setContentCompressionResistancePriority:1 forOrientation:NSLayoutConstraintOrientationHorizontal];
        [_controls addObject:control];
        [_status addObject:status];
        [cells addObject:@[ label, control, status ]];
    }
    _grid = [NSGridView gridViewWithViews:cells];
    _grid.translatesAutoresizingMaskIntoConstraints = NO;
    _grid.rowSpacing = 6;
    _grid.columnSpacing = 8;
    _grid.rowAlignment = NSGridRowAlignmentFirstBaseline;
    // The problems' column takes what is left of the width rather than a width of its own: a column 150 wide makes the panel 493
    // wide, past the console's narrowest frame for it (420), and its notes are cut off at the edge.
    if (_grid.numberOfColumns == 3) [_grid columnAtIndex:0].xPlacement = NSGridCellPlacementTrailing;
    [_document addSubview:_grid];
    [NSLayoutConstraint activateConstraints:@[
        [_grid.topAnchor constraintEqualToAnchor:_document.topAnchor constant:4],
        [_grid.leadingAnchor constraintEqualToAnchor:_document.leadingAnchor],
        [_grid.trailingAnchor constraintEqualToAnchor:_document.trailingAnchor],
        [_grid.bottomAnchor constraintEqualToAnchor:_document.bottomAnchor constant:-4],
    ]];
    _scrollHeight.constant = MIN(520.0, 30.0 * rows.size() + 8);
    [self updateTimeEditability];
    // Fit the window to the rows (keeping any width the user gave it). In the console the content is in its frame, and the window,
    // hidden, keeps its own width rather than the frame's: it comes back as it was.
    NSView *root = _root;
    [root layoutSubtreeIfNeeded];
    NSSize fit = root.fittingSize;
    NSWindow *own = _host.window;
    CGFloat width = root.window == own ? NSWidth(root.frame) : [own contentRectForFrameRect:own.frame].size.width;
    [own setContentSize:NSMakeSize(MAX(width, fit.width), fit.height)];
}

- (std::vector<std::pair<std::string, std::string>>)values {
    std::vector<std::pair<std::string, std::string>> out;
    for (size_t i = 0; i < _rows.size(); ++i)
        out.emplace_back(_rows[i].name, _controls[i].stringValue.UTF8String ?: "");
    return out;
}

- (std::string)valueForField:(const std::string &)name {
    NSInteger i = [self indexOf:name];
    return i < 0 ? std::string() : std::string(_controls[(NSUInteger)i].stringValue.UTF8String ?: "");
}

- (void)setValue:(const std::string &)value forField:(const std::string &)name {
    NSInteger i = [self indexOf:name];
    if (i >= 0) _controls[(NSUInteger)i].stringValue = ADIFString(value);
}

- (void)setChoices:(const std::vector<std::string> &)choices forField:(const std::string &)name {
    NSInteger i = [self indexOf:name];
    if (i < 0 || ![_controls[(NSUInteger)i] isKindOfClass:NSComboBox.class]) return;
    NSComboBox *c = (NSComboBox *)_controls[(NSUInteger)i];
    NSString *keep = c.stringValue;
    [c removeAllItems];
    for (const std::string &v : choices) [c addItemWithObjectValue:ADIFString(v)];
    c.stringValue = keep;
}

- (void)setRowStatus:(const std::vector<std::pair<int, std::string>> &)status {
    for (size_t i = 0; i < _status.count && i < status.size(); ++i) {
        _status[i].stringValue = ADIFString(status[i].second);
        _status[i].toolTip = ADIFString(status[i].second);
        _status[i].textColor = severityColor(status[i].first);
    }
}

- (void)setSummary:(const std::string &)text severity:(int)severity {
    _summary.stringValue = ADIFString(tr(text));  // a fixed text in the user's language
    _summary.textColor = severityColor(severity);
}

- (void)announceSummary {
    ui::announce(_summary.stringValue);
}

#pragma mark - The spot boxes

- (BOOL)spotCluster {
    return _spotCluster.state == NSControlStateValueOn;
}

- (void)setSpotCluster:(BOOL)on {
    _spotCluster.state = on ? NSControlStateValueOn : NSControlStateValueOff;
}

- (BOOL)spotPota {
    return _spotPota.state == NSControlStateValueOn;
}

- (void)setSpotPota:(BOOL)on {
    _spotPota.state = on ? NSControlStateValueOn : NSControlStateValueOff;
}

- (void)spotChanged:(id)sender {
    if (self.onSpotChanged) self.onSpotChanged();
}

- (void)setSpotReady:(BOOL)cluster clusterTip:(NSString *)clusterTip pota:(BOOL)pota potaTip:(NSString *)potaTip {
    _spotClusterReady = cluster;
    _spotPotaReady = pota;
    _spotCluster.enabled = YES;
    _spotCluster.toolTip = clusterTip;
    _spotPota.enabled = YES;
    _spotPota.toolTip = potaTip;
}

- (BOOL)spotClubsota {
    return _spotClubsota.state == NSControlStateValueOn;
}
- (void)setSpotClubsota:(BOOL)on {
    _spotClubsota.state = on ? NSControlStateValueOn : NSControlStateValueOff;
}
- (BOOL)spotHrdlog {
    return _spotHrdlog.state == NSControlStateValueOn;
}
- (void)setSpotHrdlog:(BOOL)on {
    _spotHrdlog.state = on ? NSControlStateValueOn : NSControlStateValueOff;
}
- (BOOL)spotOpenHamClock {
    return _spotOpenHamClock.state == NSControlStateValueOn;
}
- (void)setSpotOpenHamClock:(BOOL)on {
    _spotOpenHamClock.state = on ? NSControlStateValueOn : NSControlStateValueOff;
}

// An account's box: its row shows while the account is set up and on.
- (void)showSpotBox:(NSButton *)box row:(NSInteger)row shown:(BOOL)shown tip:(NSString *)tip {
    [_spotGrid rowAtIndex:row].hidden = !shown;
    box.toolTip = tip;
}
- (void)setSpotClubsotaShown:(BOOL)shown ready:(BOOL)ready tip:(NSString *)tip {
    _spotClubsotaReady = ready;
    [self showSpotBox:_spotClubsota row:2 shown:shown tip:tip];
}
- (void)setSpotHrdlogShown:(BOOL)shown ready:(BOOL)ready tip:(NSString *)tip {
    _spotHrdlogReady = ready;
    [self showSpotBox:_spotHrdlog row:3 shown:shown tip:tip];
}
- (void)setSpotOpenHamClockShown:(BOOL)shown ready:(BOOL)ready tip:(NSString *)tip {
    _spotOpenHamClockReady = ready;
    [self showSpotBox:_spotOpenHamClock row:4 shown:shown tip:tip];
}
- (BOOL)spotClubsotaReady {
    return _spotClubsotaReady;
}
- (BOOL)spotHrdlogReady {
    return _spotHrdlogReady;
}
- (BOOL)spotOpenHamClockReady {
    return _spotOpenHamClockReady;
}

- (BOOL)spotClusterReady {
    return _spotClusterReady;
}

- (BOOL)spotPotaReady {
    return _spotPotaReady;
}

- (void)setSpotStatus:(NSString *)text {
    _spotStatus.stringValue = text ?: @"";
    _spotStatus.toolTip = text;
    _spotStatus.hidden = _spotStatus.stringValue.length == 0;
    _logAfterGrid.active = _spotStatus.hidden;
    _logAfterStatus.active = !_spotStatus.hidden;
}

#pragma mark - Look up, the station and the buttons

- (void)setStationSummary:(NSString *)text {
    _stationSummary.stringValue = text ?: @"";
    _stationSummary.toolTip = text.length ? text : nil;
}

- (void)setNote:(NSString *)note {
    _note.stringValue = note ?: @"";
}

- (void)fieldsPressed:(id)sender {
    if (self.onCustomize) self.onCustomize();
}

- (void)spotsPressed:(id)sender {
    if (self.onSpots) self.onSpots();
}

- (void)contestPressed:(id)sender {
    if (self.onContest) self.onContest();
}

- (void)lookupChanged:(id)sender {
    NSInteger tag = _lookup.selectedItem.tag;
    if (tag == 100) {
        [self selectLookupItem];
        if (self.onEditLookupSettings) self.onEditLookupSettings(_lookupSource);
        return;
    }
    if (tag < 0 || tag > 3) {
        [self selectLookupItem];
        return;
    }
    _lookupSource = tag;
    if (self.onLookupChanged) self.onLookupChanged(_lookupSource);
}

- (NSInteger)lookupSource {
    return _lookupSource;
}

- (void)setLookupSource:(NSInteger)source {
    _lookupSource = source >= 0 && source < 4 ? source : 0;
    [self selectLookupItem];
}

- (void)selectLookupItem {
    NSInteger at = [_lookup indexOfItemWithTag:_lookupSource];
    if (at >= 0) [_lookup selectItemAtIndex:at];
}

// The callbooks in the order of Accounts, the default marked "(default)"; the menu keeps QRZ.com and HamQTH either way.
- (void)setLookupOrder:(NSArray<NSNumber *> *)sources default:(NSInteger)defaultSource {
    NSArray<NSNumber *> *order = sources.count == 2 ? sources : @[ @2, @3 ];
    for (NSUInteger i = 0; i < 2; ++i) {
        NSInteger tag = order[i].integerValue == 3 ? 3 : 2;
        NSMenuItem *item = [_lookup itemAtIndex:2 + (NSInteger)i];
        NSString *name = tag == 2 ? @"QRZ.com" : @"HamQTH";
        item.tag = tag;
        item.title = tag == defaultSource ? [NSString stringWithFormat:T(@"%@ (default)"), name] : name;
    }
    [self selectLookupItem];
}

- (void)setLookupFacts:(NSArray<NSArray<NSString *> *> *)facts message:(NSString *)message severity:(int)severity {
    for (NSView *v in [_facts.subviews copy]) [v removeFromSuperview];  // a row removed keeps its views
    while (_facts.numberOfRows > 0) [_facts removeRowAtIndex:0];
    auto label = [](NSString *text, NSColor *colour) {
        NSTextField *t = [NSTextField labelWithString:text ?: @""];
        t.font = theme::small();
        t.textColor = colour;
        t.lineBreakMode = NSLineBreakByTruncatingTail;
        return t;
    };
    _hasFacts = facts.count > 0;
    [self showDetailsLink];
    if (message.length) {
        NSTextField *note = label(message, severityColor(severity));
        note.toolTip = message;
        note.identifier = @"qso.fact.message";
        [note setContentCompressionResistancePriority:NSLayoutPriorityDefaultLow forOrientation:NSLayoutConstraintOrientationHorizontal];
        [_facts addRowWithViews:@[ [NSGridCell emptyContentView], note ]];
    }
}

- (void)showDetailsLink {
    _detailsButton.hidden = !_hasFacts || panels::shown(adif::layout::kQsoDetails);
}

- (void)showDetails:(id)sender {
    panels::setShown(adif::layout::kQsoDetails, true);
}

- (BOOL)hasField:(const std::string &)name {
    return [self indexOf:name] >= 0;
}

- (void)appendText:(const std::string &)text toField:(const std::string &)name {
    NSInteger i = [self indexOf:name];
    if (i < 0) return;
    NSTextField *f = _controls[(NSUInteger)i];
    NSString *now = [f.stringValue stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
    f.stringValue = now.length ? [NSString stringWithFormat:@"%@; %@", now, ADIFString(text)] : ADIFString(text);
    [self makeFirstResponder:f];
    NSWindow *in = _host.contentWindow;  // the window its content is in (in the console, the console's)
    // The caret after it, to finish.
    if (NSText *editor = [in fieldEditor:NO forObject:f]) editor.selectedRange = NSMakeRange(f.stringValue.length, 0);
    if (self.onChange) self.onChange();
}

- (void)setStations:(NSArray<NSString *> *)names selected:(NSInteger)index {
    [_station removeAllItems];
    [_station addItemWithTitle:T(@"From the log")];
    for (NSString *n in names) [_station addItemWithTitle:n];
    [_station.menu addItem:[NSMenuItem separatorItem]];
    [_station addItemWithTitle:T(@"Edit Profiles…")];
    [_station selectItemAtIndex:index >= 0 && index <= (NSInteger)names.count ? index : 0];
}

- (void)stationChanged:(NSPopUpButton *)sender {
    NSInteger i = sender.indexOfSelectedItem;
    BOOL edit = i == sender.numberOfItems - 1;
    if (self.onStationChosen) self.onStationChosen(edit ? -1 : i);
}

- (void)setTarget:(const std::string &)documentName {
    _targetText = [T(@"Logging to: ") stringByAppendingString:ADIFString(documentName)];
    if (!_editing) _target.stringValue = _targetText;
}

#pragma mark - Editing a logged QSO

- (void)setEditing:(NSString *)heading {
    BOOL on = heading != nil;
    if (on && !_editing) _clockWas = _currentTime.state;
    BOOL was = _editing;
    _editing = on;
    _target.stringValue = on ? heading : _targetText ?: @"";
    _target.textColor = on ? NSColor.controlAccentColor : theme::faint();
    _log.title = on ? T(@"Save Changes") : T(@"Log QSO");
    _cancelEdit.hidden = !on;
    _close.keyEquivalent = on ? @"" : @"\033";  // Esc cancels the edit while there is one
    _cancelEdit.keyEquivalent = on ? @"\033" : @"";
    if (on || was) {
        _currentTime.state = on ? NSControlStateValueOff : _clockWas;
        _currentTime.enabled = !on;
        [self updateTimeEditability];
    }
}

- (void)cancelEditPressed:(id)sender {
    if (self.onCancelEdit) self.onCancelEdit();
}

#pragma mark - The time

- (void)refreshTime {
    std::time_t now = std::time(nullptr);
    std::tm utc{};
    gmtime_r(&now, &utc);
    char date[16], tod[16];
    std::strftime(date, sizeof date, "%Y%m%d", &utc);
    std::strftime(tod, sizeof tod, _timeDigits == 4 ? "%H%M" : "%H%M%S", &utc);
    [self setValue:date forField:"QSO_DATE"];
    [self setValue:tod forField:"TIME_ON"];
}

- (void)updateTimeEditability {
    BOOL editable = !self.useCurrentTime;
    for (const char *name : {"QSO_DATE", "TIME_ON"}) {
        NSInteger i = [self indexOf:name];
        if (i >= 0) {
            _controls[(NSUInteger)i].editable = editable;
            _controls[(NSUInteger)i].enabled = editable;
        }
    }
    [_timer invalidate];
    _timer = nil;
    if (!editable) {
        [self refreshTime];
        __weak ADIFQsoPanel *me = self;
        _timer = ui::every(1.0, self, ^(NSTimer *timer) { [me tick:timer]; }, ui::TimerModes::Common);
    }
}

- (void)tick:(NSTimer *)timer {
    if (!self.shown) return;
    [self refreshTime];
}

- (void)currentTimeChanged:(id)sender {
    [self updateTimeEditability];
    if (self.onChange) self.onChange();
}

#pragma mark - Editing and showing

- (void)controlTextDidChange:(NSNotification *)notification {
    if (self.onChange) self.onChange();
}

- (void)comboBoxSelectionDidChange:(NSNotification *)notification {
    // The combo box's string updates after this notification.
    dispatch_async(dispatch_get_main_queue(), ^{
        if (self.onChange) self.onChange();
    });
}

- (void)focusField:(const std::string &)name {
    NSInteger i = [self indexOf:name];
    if (i >= 0) [self makeFirstResponder:_controls[(NSUInteger)i]];
}

// The keyboard in its content, through its host: in the window its content is in (in the console, the console's).
- (BOOL)makeFirstResponder:(NSResponder *)responder {
    return [_host makeFirstResponder:responder];
}

- (BOOL)focusAgain {
    return [_host askAgain];
}

- (BOOL)shown {
    return _host.shown;
}

- (BOOL)putAway {
    return _host.putAway;
}

- (void)show {
    [self updateTimeEditability];
    [_host show];
}

- (void)hide {
    [_host hide];  // in the console, its frame closes
}

- (void)logPressed:(id)sender {
    [self makeFirstResponder:nil];  // commit the field being edited
    if (self.useCurrentTime && !_editing) [self refreshTime];
    if (self.onLog) self.onLog();
}

- (void)closePressed:(id)sender {
    [self hide];
}

- (void)stopClock {
    [_timer invalidate];
    _timer = nil;
}

@end
