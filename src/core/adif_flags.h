// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// Flags for the DXCC entities, shown beside their names and calls on the Interactive Map: an entity's own ISO 3166-1
// code's flag where it has one (Guam, Åland, Heard I.), else its country's (Alaska, Corsica, Crete); Unicode's for codes
// ISO reserves (Canary Is. IC, Ceuta & Melilla EA, Clipperton CP, Ascension AC, Tristan da Cunha TA); the RGI tag sequences
// of England, Scotland and Wales (Northern Ireland, which has none, the UK's); the UN's for the UN and ITU headquarters;
// Antarctica's in the Antarctic Treaty area. None for the Spratly Is. and Scarborough Reef (disputed), the Sovereign
// Military Order of Malta, or deleted entities.
//
// Sources:  checked 2026-10-24 against three other tables (adif_flags.cpp says where they differ); every code an RGI emoji
//           flag in Unicode's emoji-sequences.txt 18.0 (2026-04-30).
#pragma once

#include <string>

namespace adif {

/// The entity's flag code: an ISO 3166-1 alpha-2 code, a reserved one Unicode draws, "UN", or "GB-ENG", "GB-SCT",
/// "GB-WLS"; empty for none.
std::string dxccFlagCode(int dxcc);
/// The entity's flag as text: an emoji (two regional indicator letters, or a tag sequence); empty for none.
std::string dxccFlag(int dxcc);

}  // namespace adif
