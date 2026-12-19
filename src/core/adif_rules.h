// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The rules ADIF Lint checks: one per diagnostic code, with where in the ADIF specification it comes from, the file
// formats it applies to, and what it asks. What the specification asks that ADIF Lint does not check is listed too, with
// the reason.
//
// Every diagnostic lint() and lintAdx() make carries one of these codes. The conformance tests (tests/conformance/) hold,
// for each rule and format, a case that breaks it and a case that keeps it, and docs/RULES.md is made from this table and
// those cases (conformance_tests --write-doc).
#pragma once

#include <cstddef>
#include <string_view>

namespace adif {

/// The file formats a rule applies to: ADI, ADX or both (a Rule's formats).
enum RuleFormats : unsigned char { kRuleAdi = 1, kRuleAdx = 2, kRuleBoth = 3 };

/// A rule of the catalogue.
struct Rule {
    const char *code;      ///< the diagnostic code: stable, as scripts and Check Log use it
    const char *group;     ///< its place in docs/RULES.md (ruleGroups())
    const char *section;   ///< where the rule comes from: "IV.A.1", "Resources III.C", "POTA"...
    unsigned char formats; ///< RuleFormats
    const char *severity;  ///< "error", "warning", "note", or several, "error, warning"
    const char *requires;  ///< what a conforming file does, in a sentence
    const char *notes;     ///< how ADIF Lint applies it (exceptions, severity choices), or ""
    const char *untested;  ///< why no file can break it, so no case can, or nullptr
};

/// A statement of the specification that ADIF Lint does not check, and why.
struct Unchecked {
    const char *section;    ///< where the specification says it
    const char *statement;  ///< what it says
    const char *why;        ///< why ADIF Lint doesn't check it
};

/// Every rule; `count` gets how many. docs/RULES.md lists them by group (ruleGroups()), in this order within each.
const Rule *ruleTable(size_t *count);
/// The rule with this diagnostic code; nullptr for a code the catalogue doesn't have.
const Rule *findRule(std::string_view code);
/// The groups, in the order docs/RULES.md lists them; `count` gets how many.
const char *const *ruleGroups(size_t *count);
/// What the specification asks that ADIF Lint doesn't check; `count` gets how many.
const Unchecked *uncheckedTable(size_t *count);

}  // namespace adif
