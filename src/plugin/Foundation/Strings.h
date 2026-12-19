// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// Text between the plugin and the core: an NSString from a std::string and back, and the plugin's ways of ordering and joining
// text.
#pragma once

#import <Foundation/Foundation.h>

#include <string>
#include <vector>

/// `s` as an NSString, read as UTF-8, falling back to Latin-1 where it isn't valid UTF-8.
NSString *ADIFString(const std::string &s);
/// `s` as UTF-8; empty for nil.
std::string ADIFStd(NSString *s);
/// Table order (adif::naturalCompare): plain numbers by value, other text with digit runs by value, ignoring case. Less than, equal
/// to or greater than zero, as strcmp.
int ADIFNaturalCompare(const std::string &a, const std::string &b);
/// The items with `sep` between them; no separator goes before an item while the result is still empty, so empty items at the start
/// leave none.
std::string ADIFJoined(const std::vector<std::string> &v, const char *sep);
