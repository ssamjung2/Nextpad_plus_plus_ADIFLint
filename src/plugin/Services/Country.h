// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The country table (AD1C's Big CTY cty.csv) for New QSO, Enrich from Country Data, the Map and the other places that work
// out a call's DXCC entity: the copy downloaded by Settings → Reference Data → Country data → Update (ADIFLint-cty.csv in
// the plugin config folder), else the copy installed next to ADIFLint.dylib.
//
// Settings: countryRelease (the release downloaded; stored key: never renamed).
// Network:  none here: the download is Lookup.h's ADIFDownloadCountryData.
#pragma once

#import <Foundation/Foundation.h>

#include "adif_country.h"

/// The table, loaded on first use; empty when no copy could be read.
const adif::CountryTable &ADIFCountries(void);
/// The status line for Settings: "346 DXCC entities and prefixes (bigcty-20260915, downloaded)." or "(installed with ADIF
/// Lint).", or, with no table, a sentence asking for Update.
NSString *ADIFCountryDataStatus(void);
/// Downloads the newest release, checks that it parses, saves it and uses it; `message` says what happened. Completion on
/// the main queue.
void ADIFUpdateCountryData(void (^done)(BOOL ok, NSString *message));
