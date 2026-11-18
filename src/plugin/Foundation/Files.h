// Files read and written whole, and the parts of a path's name (the log tools', the logs folder's and Export CSV's).
#pragma once

#include <cstddef>
#include <string>

namespace files {

std::string fileName(const std::string &path);
std::string stem(const std::string &name);
bool writeFile(const std::string &path, const std::string &data, std::string *error);
bool readFile(const std::string &path, size_t limit, std::string *out, std::string *error);

}  // namespace files
