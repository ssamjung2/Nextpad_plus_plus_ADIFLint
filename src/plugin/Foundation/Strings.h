// Text between the plugin and the core: an NSString from a std::string and back.
#pragma once

#import <Foundation/Foundation.h>

#include <string>

NSString *ADIFString(const std::string &s);  // UTF-8, falling back to Latin-1
std::string ADIFStd(NSString *s);
// Table order: plain numbers by value, other text with digit runs by value, ignoring case.
int ADIFNaturalCompare(const std::string &a, const std::string &b);
