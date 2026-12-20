// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// Files read and written whole, and the parts of a path's name (the log tools', the logs folder's and Export CSV's).
#pragma once

#include <cstddef>
#include <string>

namespace files {

/// The last part of `path`, after its last slash (all of it when it has none).
std::string fileName(const std::string &path);
/// `name` without its extension (from its last dot); as it is when it has none, or when its only dot is its first character.
std::string stem(const std::string &name);
/// Writes `data` to `path` atomically, replacing what is there. False on failure, with the reason in `error` (when not null), in
/// the user's language.
bool writeFile(const std::string &path, const std::string &data, std::string *error);
/// Reads the whole of `path` into `out`. False when it can't be read or is larger than `limit` bytes, with the reason in `error`
/// (when not null), in the user's language; `out` is left as it was then.
bool readFile(const std::string &path, size_t limit, std::string *out, std::string *error);

}  // namespace files
