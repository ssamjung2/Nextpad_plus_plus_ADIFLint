// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// ADIF Lint's own words (menus, windows, messages) in the language the user reads Nextpad++ in: a table per language
// (data/lang/<code>.json, its format at Table), keyed by the English text, so whatever a table lacks shows in English.
// {name} placeholders are filled after translating, so a translation may move them. printf placeholders (%@, %zu, %s…)
// are filled by the caller afterwards: a translation keeps the same ones, in the same order or numbered (%1$@).
//
// Threading: the table in use is read and replaced atomically, so tr, trf and trp may be called on any thread.
// See:       CONTRIBUTING.md, "Translations".
#pragma once

#include <initializer_list>
#include <map>
#include <memory>
#include <string>
#include <string_view>
#include <unordered_map>
#include <utility>
#include <vector>

/// Marks text for the tables that is translated where it is shown (a table's names, say).
#define N_(text) text

namespace adif::i18n {

/// A language's table, read from its file in data/lang/ (fr.json, for French):
///
///     {"meta": {"language": "fr", "name": "Français", "note": "..."},
///      "strings": {"Check Log...": "Vérifier le journal...",
///                  "{n} record|{n} records": {"one": "{n} enregistrement", "other": "{n} enregistrements"}}}
///
/// A plural's key is its English one and other forms joined by "|"; its forms are the language's CLDR plural categories
/// (one, other, and many for French and Spanish millions). A key may end in "##context" where one English word needs
/// different translations ("Solid##line", "Solid##fill"); the context isn't shown.
struct Table {
    std::string language, name, note;  ///< "fr", "Français", how it was made.
    std::unordered_map<std::string, std::string> strings;  ///< English to the language's text.
    std::unordered_map<std::string, std::map<std::string, std::string>> plurals;  ///< "one|other" to category to text.
};
/// A table from its JSON; false, with why, when it isn't one (it needs meta.language and strings).
bool parseTable(std::string_view json, Table *out, std::string *why);

/// Puts a table in use (nullptr: English); at the start, and when the language changes.
void use(std::shared_ptr<const Table> table);
/// The language in use: its table's code, "en" when none.
std::string language();

/// The text in the language in use (the English when the table lacks it); a "##context" isn't shown.
std::string tr(std::string_view english);
/// The values for a text's {name} placeholders: name, value.
using Args = std::initializer_list<std::pair<std::string_view, std::string>>;
/// tr, with the {name} placeholders filled.
std::string trf(std::string_view english, Args args);
/// A count: from the English singular and plural forms, the form the language uses for n, with {n} and then args filled.
std::string trp(std::string_view one, std::string_view other, long long n, Args args = {});

/// The CLDR cardinal plural category of a whole number in a language: "one", "other" or "many".
const char *pluralCategory(std::string_view language, long long n);

/// The placeholders in a text, in order: {name}, and printf conversions (%@, %zu, %1$@…).
std::vector<std::string> placeholders(std::string_view text);
/// {name} filled from args, in one pass (a value is never filled itself); other placeholders left alone.
std::string fill(std::string_view text, Args args);
/// fill, with the values in a vector.
std::string fill(std::string_view text, const std::vector<std::pair<std::string, std::string>> &args);

}  // namespace adif::i18n
