// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// New QSO's calls for the shell and the panel table: its command, whether it shows, and what it follows (the radio, a spot, the
// document, the station, the accounts, a logged QSO to edit). New QSO is the QSO panel's logic (NewQso.mm, its lookup in
// QsoLookup.mm, the edit of a logged QSO in QsoEdit.mm); its view is QsoPanel.h.
//
// See:  docs/reference/qso-panel.md, "Logging a contact".
#pragma once

#include "adif_tools.h"

#include <string>
#include <utility>
#include <vector>

namespace newqso {

/// Whether its window shows, or its frame in the console; false until it is first made.
bool qsoVisible();
/// Hands its fields on and works QSO Details out, then checks its values a moment later (a later call replaces that check); the
/// check is skipped when New QSO doesn't show by then.
void scheduleQsoCheck();
/// The radio's frequency and mode (Services/Radio.h), in the rows it shows, while it follows the radio.
void followRadio();
/// A spot picked (in the Spots panel or on the Map): opens New QSO when it is closed, fills it from the spot, and puts the
/// keyboard in RST_RCVD.
void useSpot(const std::vector<std::pair<std::string, std::string>> &fields);
/// The Activation view's mode toggle: whether a group can be chosen (New QSO is open with a MODE row, and doesn't follow a radio
/// that gives its mode).
bool canSetMode();
/// New QSO's MODE in `group` (0 CW, 1 phone, 2 data, adif::modeGroup's): CW; the phone mode of the log's last phone QSO, else SSB;
/// the data mode (and submode) of its last data QSO, else FT8. Its check follows (the default reports with it).
void setModeGroup(int group);
/// Spot Myself (the Activation view's toolbar), for New QSO's QSO and the station: empty when it can spot you, else why not.
std::string spotMyselfBlocked();
/// Spots you at your park on New QSO's frequency and mode (Services/LogSpot.h), saying what it did under the spot boxes and in the
/// console's status line. While a contest runs it asks first, as a sheet on `window` (app-modal with none).
void spotMyself(NSWindow *window);
/// What it is logging to (the document, then the activation's or contest's state), in its window and the console's status line.
void refreshQsoTarget();
/// New QSO... on the active document: on text that isn't a log, a tip and nothing else; otherwise its rows made afresh, and the
/// panel shown with the keyboard in CALL.
void cmdNewQso();
/// Shown by the shell (a layout, Start Logging, the panel table): opened as New QSO... does, or moved with what is typed kept.
void openPanel();
/// Opens it, or closes it when it shows (in the console, its frame).
void toggleNewQso();
/// Edit in QSO Panel (the Log Table's, through Services/ChosenQso.h): opens New QSO when it is closed and shows `record`'s fields
/// in its rows, what was typed kept aside; Save Changes writes the fields changed into that record of the active log, as one undo
/// step, and Cancel leaves it as it was. Either brings back what was typed (QsoEdit.mm).
void editLogged(const adif::Record &record);
/// Whether a logged QSO is being edited.
bool editingLogged();
/// The station profile or activation changed: its rows follow, the station fields from it, while it shows.
void stationChanged();
/// Another document became active (or the active one was saved): when it is a log (`isLog`) and not the one the QSO just logged
/// went in, QSO Details and the Static Map let that QSO go, as they do when the next call is typed. Whether or not New QSO shows.
void documentActivated(bool isLog);

/// QSO Details worked out for its contact; nothing while QSO Details doesn't show.
void updateQsoDetails();
/// The accounts changed: Look up's callbooks, in their order, and its default. `startWithDefault`: Look up moves to the default
/// callbook, when there is one, and looks the call up again.
void refreshLookupAccounts(bool startWithDefault);

}  // namespace newqso
