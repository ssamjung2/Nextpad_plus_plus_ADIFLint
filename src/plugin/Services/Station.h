// Station profiles (named sets of your station's fields) and the running activation
// (started and finished in Start Activation, Tools/StartActivation.h). New QSO asks
// this module which station fields to write.
#pragma once

#import <Cocoa/Cocoa.h>

#include "adif_profiles.h"

#include <string>
#include <vector>

namespace station {

std::vector<adif::StationProfile> profiles();  // from ADIFLint-profiles.adi in the config folder
// The profiles as Settings' Profiles page edits them: written at once; New QSO and Operating Aids'
// scripts follow. False when the file could not be written.
bool saveProfiles(const std::vector<adif::StationProfile> &list);
std::string profilesFile();  // its path ("" when Nextpad++ gives no config folder)
void cmdStationProfiles();   // Settings, at its station profiles
// Station Facts (what Operating Aids' scripts say of your station: name, QTH, rig, antenna, power,
// licensed, age, weather, club, a line about it): Settings' Profiles, at New QSO's profile's facts.
void cmdStationFacts();
// The profile whose log `call` is (its STATION_CALLSIGN): New QSO's profile when it has that callsign
// (or `call` is empty), else the first with it. False when none.
bool profileForCall(const std::string &call, adif::StationProfile *out);

// The running activation, kept in ADIFLint.ini so it survives a restart (Start Activation keeps it): never active without
// references.
struct Activation {
    bool active = false;
    adif::Program program = adif::Program::POTA;
    std::vector<std::string> refs;
};
Activation activation();

// The active profile, the one in use for operating now: New QSO's Station popup, the Settings Station page's control,
// and a profile's Activate. 0 the log's own fields, 1... the profiles. A change posts ADIFSettingChangedNotification (qsoProfile),
// once the station follows it; the default's, the same (profileDefault).
NSInteger chosenProfile();
void chooseProfile(NSInteger index);
// The default profile: the one made active each time the plugin starts ("profileDefault": its name; "" none).
std::string defaultProfile();
void setDefaultProfile(const std::string &name);
void applyDefaultProfile();  // NPPN_READY

// The fields New QSO writes for your station: the chosen profile, then the running
// activation's (MY_SIG, MY_POTA_REF...). Empty when the log's own carry over.
adif::FieldList stationFields();
std::string stationLabel();  // "profile Portable, activating US-7929" or ""

/// The running activation's progress in this log, a reference at a time: "US-7929 today: 8 of 10", with its count and what it needs
/// (0: no QSO with it yet, and the line says so for them all). Empty when there is none running.
struct ActivationProgress {
    std::string text;
    size_t qsos = 0, needed = 0;
};
std::vector<ActivationProgress> activationCounts(std::string_view text, const adif::DocModel &m);
std::string activationProgress(std::string_view text, const adif::DocModel &m);  // their lines in one, or ""

}  // namespace station
