// ADIFLint.mm's state and file-scope helpers, shared with the files split from it (windowing spike, H3 and H5).
// A known, temporary break of the layer rule (WINDOWING_ARCHITECTURE.md, 10.3): content reaches into the shell's
// state here. Each item names the file that defines it and the files that use it; steps H2 and H8 remove them.
#pragma once

#import <Cocoa/Cocoa.h>

#import "Services/Lookup.h"
#import "Panels/Qso/QsoPanel.h"
#import "Panels/Qso/QsoFieldsWindow.h"
#include "NppPluginInterfaceMac.h"
#include "adif_edit.h"
#include "adif_enrich.h"
#include "adif_lint.h"
#include "adif_profiles.h"
#include "adif_styles.h"

#include <cstdint>
#include <map>
#include <optional>
#include <set>
#include <string>
#include <vector>

namespace pluginstate {

// ── ADIFLint.mm (the shell) ──

// The plugin's state (ADIFLint.mm): used by every file split from it.
struct PluginState {
    std::set<intptr_t> openedBuffers;  // the buffers activated so far: a buffer's first activation is its opening
    std::string qsoTargetLine;  // what New QSO says it is logging to, for the layout's status bar
    adif::FieldList qsoSpotFields;          // New QSO's fields at its last check, for its spot boxes

    // New QSO window
    ADIFQsoPanel *qso = nil;
    ADIFQsoFieldsWindow *qsoFieldsPanel = nil;
    std::vector<adif::QsoField> qsoFields;  // the rows, with which ones carry over
    std::string qsoMode;                    // MODE at the last check, to follow mode changes
    int64_t qsoToken = 0;

    // New QSO's call lookup (country data, QRZ.com, HamQTH)
    struct {
        std::string call;                           // the call last looked up
        std::map<std::string, std::string> filled;  // fields the lookup filled, with what it put there
        adif::FieldMap callbook;                    // the callbook's data for `call`
        std::string service;                        // the callbook that answered ("QRZ.com"), "" none
        bool away = false;                          // a portable or park station: the callbook's place is its home
        std::string message;                        // the callbook's notice or error, for under the facts
        std::string worked;                         // your QSOs with the call: this log's and the logs folder's (the check's)
        ADIFCallbookClient *client = nil;
        NSInteger clientSource = -1;
        int64_t token = 0;
    } lookup;
};
extern PluginState g;

// ── Panels/Qso/NewQso.mm ──

bool qsoVisible();  // Panels/Qso/QsoLookup.mm, ADIFLint.mm (and adifhost::newQsoShown)
// The last check of New QSO's values, for Operating Aids: whether it is a duplicate, what is missing.
// Panels/Aids/AidsPanel.mm.
struct QsoState {
    bool duplicate = false;
    std::vector<std::string> missing;
};
extern QsoState gQsoState;
void scheduleQsoCheck();  // Panels/Qso/QsoLookup.mm, ADIFLint.mm
// keepStation false: the station changed, so station fields come from it, not the window.
void loadQsoRows(NppHandle h, const adif::LintResult &r, bool keepValues, bool keepStation = true);
void followRadio();  // ADIFLint.mm
void useSpot(const std::vector<std::pair<std::string, std::string>> &fields);  // ADIFLint.mm
void refreshQsoTarget();  // ADIFLint.mm
void cmdNewQso();  // ADIFLint.mm (and adifhost::openNewQso)
void toggleNewQso();    // ADIFLint.mm (adifhost::toggleNewQso)
void stationChanged();  // ADIFLint.mm (adifhost::stationChanged)

// ── Panels/Qso/QsoLookup.mm ──

std::string qsoValue(const char *name);  // Panels/Aids/*
void updateQsoDetails();  // PanelTable.mm, Panels/Qso/NewQso.mm
void runLookup();  // Panels/Qso/NewQso.mm
void refreshLookupAccounts(bool startWithDefault);  // Panels/Qso/NewQso.mm, ADIFLint.mm (adifhost::lookupAccountsChanged)

// ── Panels/Aids ──

std::optional<adif::styles::OperatingStyle> aidsStyle();  // Aids.mm; Panels/Qso/NewQso.mm, Panels/Aids/AidsPanel.mm
void updateAids(bool pause, bool logged);  // AidsPanel.mm; Panels/Qso/*

}  // namespace pluginstate
