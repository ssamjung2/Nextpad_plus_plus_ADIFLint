// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The QSO panel's form as it shows, apart from the record it writes: each field's group (who fills it: your station, you for this
// contact, the radio, the clock, the lookup, the services), the lines the groups are laid out in, the fields' names in plain
// words, what a folded group's line says, the line under the call, and the line over Log QSO. The record keeps the log's own field order: nothing
// here changes what is written.
//
// See:       docs/design/PANEL_PRESENTATIONS.md, "QSO"; docs/reference/qso-panel.md, "Logging a contact".
#pragma once

#include "adif_needs.h"
#include "adif_profiles.h"

#include <cstddef>
#include <string>
#include <string_view>
#include <vector>

namespace adif::qsoform {

/// The form's groups, in the order they show. Station, Lookup and Status fold to a line each.
enum class Group { Station, Call, Contact, Radio, Time, Lookup, Status };
/// The group a field shows in, always the same one, so that nothing moves as a contact is typed or looked up. A running contest's
/// exchange (`exchange`, contestRows) is typed, so it is in Contact whatever it is (CQZ, ITUZ).
Group groupOf(std::string_view field, const std::vector<std::string> &exchange = {});
/// Whether a group folds to one line.
bool folds(Group group);

/// A field in a line of the form.
struct Cell {
    size_t row = 0;     ///< Its place in the fields `lines` was given.
    double weight = 1;  ///< Its share of the line's width.
};
/// Fields side by side.
struct Line {
    Group group = Group::Contact;
    std::vector<Cell> cells;
};
/// The form's lines, group by group, for the fields it asks for: every field once. In each group the fields keep the order given,
/// but for the pairs that are read together (both reports first, then the exchange; band, frequency, mode, submode; date, time).
/// A long text (a note, a comment, an address) has a line to itself.
std::vector<Line> lines(const std::vector<std::string> &fields, const std::vector<std::string> &exchange = {});

/// A field's name in plain words ("Report sent", translated), or the ADIF name when it has none here.
std::string label(std::string_view field);

/// What a folded group's line says of its fields: Lookup's country, zones and continent, Status's fields that are set with their
/// values; "" when nothing is.
std::string foldedText(Group group, const FieldList &fields);

/// The one reason of contactInterest's that the line under the call shows: a duplicate before everything, then park to park, the
/// watch list, what is new, and what is known of the call. nullptr when there is none.
const Interest *verdict(const std::vector<Interest> &why);

/// The line over Log QSO.
struct Ready {
    bool ok = false;   ///< Log QSO would log it.
    std::string text;  ///< Translated.
};
/// What stops Log QSO (the fields still missing, as `label` names them; else the first problem), or that it is ready, and where it will
/// also be spotted (`spots`, translated names): a spot can't be taken back, so it is said before.
Ready ready(const std::vector<std::string> &missing, const std::string &problem, const std::vector<std::string> &spots);

}  // namespace adif::qsoform
