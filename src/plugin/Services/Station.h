// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// Station profiles (named sets of your station's fields, kept in ADIFLint-profiles.adi in the plugin config folder), the
// active and default profiles, and the running activation (started and finished in Start Activation, Tools/StartActivation.h).
// New QSO asks this module which station fields to write.
//
// Settings: qsoProfile (the active profile) and profileDefault, written here; the running activation read from
//           activationActive, activationProgram and activationRefs, which Start Activation writes.
// See:      docs/reference/profiles-and-activations.md, "Station profiles and activations".
#pragma once

#import <Cocoa/Cocoa.h>

#include "adif_profiles.h"

#include <string>
#include <vector>

namespace station {

/// The station profiles, read from ADIFLint-profiles.adi in the plugin config folder (read again only when the file changed).
std::vector<adif::StationProfile> profiles();
/// Saves the profiles as Settings' Station & Profiles page edits them, at once; New QSO and Operating Aids' scripts follow.
/// False when the file could not be written.
bool saveProfiles(const std::vector<adif::StationProfile> &list);
/// The profiles file's path ("" when Nextpad++ gives no config folder).
std::string profilesFile();
/// Opens Settings at its station profiles (the Station & Profiles page's list).
void cmdStationProfiles();
/// Station Facts (what Operating Aids' scripts say of your station: name, QTH, rig, antenna, power, licensed, age, weather,
/// club, a line about it): opens Settings' Station & Profiles page at the active profile's facts, else the first profile's.
void cmdStationFacts();
/// The profile whose log `call` is (its STATION_CALLSIGN): the active profile when it has that callsign (or `call` is empty),
/// else the first with it. False when none.
bool profileForCall(const std::string &call, adif::StationProfile *out);

/// The running activation, kept in ADIFLint.ini so it survives a restart (Start Activation keeps it): never active without
/// references.
struct Activation {
    bool active = false;                          ///< an activation is running
    adif::Program program = adif::Program::POTA;  ///< its program: POTA, WWFF or SOTA
    std::vector<std::string> refs;                ///< its references, as the program writes them
};
/// The running activation, read from the settings; not active when its references can't be read.
Activation activation();

/// The active profile, the one in use for operating now: New QSO's Station popup, the Station & Profiles page's control, and a
/// profile's Activate. 0 the log's own fields, 1... the profiles.
NSInteger chosenProfile();
/// Makes a profile active (0: the log's own fields; one out of range is the same). Posts ADIFSettingChangedNotification
/// (qsoProfile) once the station follows it.
void chooseProfile(NSInteger index);
/// The default profile: the one made active each time the plugin starts ("profileDefault": its name; "" none).
std::string defaultProfile();
/// Sets the default profile by name ("" none); posts ADIFSettingChangedNotification (profileDefault).
void setDefaultProfile(const std::string &name);
/// At NPPN_READY: makes the default profile active, when there is one and a profile has its name.
void applyDefaultProfile();

/// The fields New QSO writes for your station: the active profile's, then the running activation's over them (MY_SIG,
/// MY_POTA_REF...). Empty when the log's own carry over.
adif::FieldList stationFields();
/// What the station is, for a status line: "profile Portable, activating US-7929", or "".
std::string stationLabel();

/// One reference's progress in the running activation: "US-7929 today: 8 of 10", with its count and what it needs.
struct ActivationProgress {
    std::string text;              ///< the line to show
    size_t qsos = 0, needed = 0;  ///< the QSOs counted, and how many it needs (both 0 on the "no QSOs yet" line)
};
/// The running activation's progress in this log, a reference at a time (POTA and SOTA count today's QSOs, WWFF all of them).
/// When none has a QSO yet, one line says so for them all. Empty when no activation is running.
std::vector<ActivationProgress> activationCounts(std::string_view text, const adif::DocModel &m);
/// activationCounts' lines in one, or "".
std::string activationProgress(std::string_view text, const adif::DocModel &m);

}  // namespace station
