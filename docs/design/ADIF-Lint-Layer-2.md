# ADIFLint Layer 2 Requirements: Record-Level Rules

| | |
|---|---|
| Status | Draft for review |
| Date | 2026-11-20 |
| Target spec | ADIF 3.1.7 (earlier versions selected by ADIF_VER) |
| Companion doc | `adif-destination-requirements.md` (research evidence) |

## 1. Purpose and scope

Layer 2 validates a **single record** for dependencies between fields and for combinations that are not allowed. It sits between field-level validation (layer 1: type, enumeration, range) and completeness profiles (layer 3: what a given destination requires).

In scope:

- Conditional dependencies (field A is only meaningful when field B is present or has a given value)
- Consistency between fields that describe the same fact (BAND and FREQ)
- Value-dependent enumerations (STATE interpreted by DXCC)
- Forbidden combinations
- The rule constructs and inputs that layer 3 reuses

Out of scope:

- Tag syntax, length specifiers, header (layer 0)
- Single-field type, enumeration and range checks (layer 1)
- Required-field sets for a destination (layer 3); layer 2 only supplies the constructs
- Cross-record checks such as duplicates and station drift (layer 4)
- Lookups against external data such as callsign-to-DXCC (layer 5)

## 2. Terms

- **Record**: one QSO record in the canonical model, independent of ADI or ADX.
- **Present**: the field exists in the record with a non-empty value. A zero-length field is treated as absent for dependency rules and is reported separately by layer 1.
- **Provenance**: where a rule comes from.
  - **S** spec table: generated from the ADIF machine-readable exports
  - **P** spec prose: derived from a field description or implementation note, cited by section and version
  - **C** consensus: not stated by the spec, but enforced consistently by multiple destinations (evidence in the companion doc)
- **Direction**: `received` (lenient, import-only values allowed) or `exported` (strict).
- **Station context**: optional data about the logging station supplied from outside the file (callsign, grid, DXCC, subdivision, valid date range).

## 3. Functional requirements

### 3.1 Rule definition

- **L2-FR-01** Every rule shall have a stable ID, a short name, a default severity, a provenance class (S, P or C), and a citation: spec version and section for S and P, the evidence reference for C.
- **L2-FR-02** A rule with provenance C shall never be worded or displayed as a specification violation. Its message shall name the practical consequence.
- **L2-FR-03** Rules shall be defined declaratively using the constructs in 3.2. A rule may fall back to code only when the constructs cannot express it, and shall still carry the full metadata of L2-FR-01.
- **L2-FR-04** Each rule shall declare the ADIF version range in which it applies. A rule shall not fire for a file whose ADIF_VER predates the fields or enumerations it depends on.
- **L2-FR-05** Each rule shall ship with at least one passing and one failing fixture record.

### 3.2 Rule constructs

The rule language shall provide these as first-class constructs:

- **L2-FR-10** `requires`: when condition X holds, field B shall be present.
- **L2-FR-11** `forbids`: when condition X holds, field B shall be absent.
- **L2-FR-12** `iff`: A is present (or has value v) if and only if B is present.
- **L2-FR-13** `at_least_one_of`: one or more of a set of fields shall be present. Needed for BAND | FREQ, STATION_CALLSIGN | OPERATOR, MODE | SUBMODE.
- **L2-FR-14** `consistent`: two fields describing the same fact shall agree under a named comparison (frequency within band range, grid contains coordinates, mode owns submode).
- **L2-FR-15** `dependent_enum`: the valid values of field B are selected by the value of field A (subdivision by DXCC, county by subdivision, submode by mode).
- **L2-FR-16** Conditions shall support presence, equality, set membership, and the lint direction.

### 3.3 Inputs

- **L2-FR-20** The engine shall take the canonical record, the spec tables for the file's ADIF version, the lint direction, and the source format (ADI or ADX).
- **L2-FR-21** The engine shall accept an optional station context. A rule that needs it shall declare so and shall report `not evaluated` when it is absent, not pass or fail.
- **L2-FR-22** When ADIF_VER is missing from the header, the engine shall use a configurable default version and emit one file-level informational diagnostic saying so.

### 3.4 Evaluation semantics

- **L2-FR-30** Field names and enumeration values shall be compared case-insensitively.
- **L2-FR-31** Cascade suppression: when a field has already failed layer 1, rules that depend on that field's value shall be skipped for that record, so one bad value produces one diagnostic.
- **L2-FR-32** In `received` direction, import-only values shall be accepted as inputs to dependency rules (mapped to their current equivalents where the spec defines one). In `exported` direction they are layer 1 errors and L2-FR-31 applies.
- **L2-FR-33** DXCC value 0 (no entity) shall exempt the record from rules that select an enumeration by DXCC.
- **L2-FR-34** Evaluation shall be deterministic and independent of field order within the record.
- **L2-FR-35** A `dependent_enum` rule shall only produce an error when the spec defines an enumeration for the selecting value. Where the spec defines none (a DXCC entity with no subdivision list), the rule shall not fire.

### 3.5 Severity

- **L2-FR-40** Default severity shall follow provenance and normative strength:

| Provenance | Spec wording | Default |
|---|---|---|
| S or P | mandatory ("must", "shall") | error |
| S or P | advisory, or enumeration on a String field | warning |
| C | n/a | warning or info |

- **L2-FR-41** A layer 3 profile may raise or lower the severity of any layer 2 rule and may disable it. A profile shall not change a rule's provenance or citation.
- **L2-FR-42** Users may override severity per rule ID in configuration. Overrides shall be visible in the diagnostic.

### 3.6 Diagnostics

- **L2-FR-50** Each diagnostic shall carry: rule ID, severity, provenance, message, the record index, the source range of every field involved (not only the first), and the citation.
- **L2-FR-51** Where a profile is active and the rule's evidence records an outcome, the message shall state what the destination does: reject, silently drop, silently alter, or warn.
- **L2-FR-52** Diagnostics shall be emitted in an LSP-compatible structure so the plugin, a CLI and the MCP server share one format.

### 3.7 Fixes

- **L2-FR-60** A rule may offer a fix tagged `safe` (derivable from the record alone with no information loss), `confirm` (plausible but changes meaning), or `suggest` (text only).
- **L2-FR-61** Only `safe` fixes may be applied in bulk. A fix shall never touch a field outside the record being fixed.
- **L2-FR-62** A fix shall preserve the formatting of untouched fields in the record.

## 4. Rule catalog

Severities are proposed defaults. Rules marked **verify** rest on my reading of the spec and need a clause-by-clause check against the 3.1.7 text before the citation is filled in.

### 4.1 Band, frequency and mode

| ID | Rule | Construct | Sev | Prov | Fix | Notes |
|---|---|---|---|---|---|---|
| L2-BAND-01 | FREQ lies within the frequency range of BAND | consistent | error | S | confirm: set BAND from FREQ | Band enumeration carries the ranges |
| L2-BAND-02 | FREQ_RX lies within the range of BAND_RX | consistent | error | S | confirm | |
| L2-BAND-03 | BAND_RX equal to BAND is redundant | consistent | info | C | safe: remove BAND_RX | LoTW emits BAND_RX only when different |
| L2-BAND-04 | FREQ_RX or BAND_RX present with neither FREQ nor BAND | requires | warning | C | suggest | |
| L2-MODE-01 | SUBMODE belongs to MODE | dependent_enum | warning | S | suggest | SUBMODE is a String field; enumeration is advisory. Verify |
| L2-MODE-02 | MODE holds a value that is a submode or import-only mode (USB, PSK31) | dependent_enum | warning (received) / error (exported) | S | safe: move to SUBMODE, set parent MODE | Wavelog silently remaps this on import |
| L2-MODE-03 | SUBMODE present without MODE | requires | warning | P | safe when the submode has one parent | POTA accepts SUBMODE alone; profile may disable |

### 4.2 Location and administrative fields

| ID | Rule | Construct | Sev | Prov | Fix | Notes |
|---|---|---|---|---|---|---|
| L2-LOC-01 | STATE requires DXCC | requires | warning | P | suggest | Resources doc: include both when one depends on the other |
| L2-LOC-02 | STATE is a valid subdivision code for DXCC | dependent_enum | error | S | suggest (name to code) | Not checkable by the official XSD. Subject to L2-FR-33, L2-FR-35 |
| L2-LOC-03 | MY_STATE requires MY_DXCC | requires | warning | P | suggest | |
| L2-LOC-04 | MY_STATE is a valid subdivision code for MY_DXCC | dependent_enum | error | S | suggest | TQSL expects the code, not the name |
| L2-LOC-05 | CNTY requires STATE; value valid for the subdivision where the spec defines a list | dependent_enum | warning | S | suggest | Advisory in the spec. Same rule for MY_CNTY. Verify |
| L2-LOC-06 | COUNTRY agrees with the entity name for DXCC | consistent | warning | S | confirm: set COUNTRY from DXCC | Same for MY_COUNTRY / MY_DXCC |
| L2-LOC-07 | GRIDSQUARE contains LAT/LON when both present | consistent | warning | C | suggest | Same for MY_GRIDSQUARE / MY_LAT / MY_LON |
| L2-LOC-08 | GRIDSQUARE_EXT requires GRIDSQUARE | requires | warning | P | suggest | Same for MY_ variants. Verify |

### 4.3 Propagation and satellite

| ID | Rule | Construct | Sev | Prov | Fix | Notes |
|---|---|---|---|---|---|---|
| L2-SAT-01 | PROP_MODE=SAT requires SAT_NAME | requires | warning | C | suggest | LoTW rejects; profile raises to error |
| L2-SAT-02 | SAT_NAME present requires PROP_MODE=SAT | requires | warning | C | safe: set PROP_MODE=SAT | LoTW wants SAT_NAME omitted otherwise |
| L2-SAT-03 | SAT_MODE present requires PROP_MODE=SAT | requires | info | C | safe | |
| L2-PROP-01 | Meteor-scatter fields (MS_SHOWER, NR_BURSTS, NR_PINGS, MAX_BURSTS) with PROP_MODE other than MS | requires | info | P | suggest | Verify |

### 4.4 Date and time

| ID | Rule | Construct | Sev | Prov | Fix | Notes |
|---|---|---|---|---|---|---|
| L2-TIME-01 | QSO end (QSO_DATE_OFF + TIME_OFF) is not before QSO start | consistent | error | P | suggest | Only when both dates are present |
| L2-TIME-02 | TIME_OFF earlier than TIME_ON with no QSO_DATE_OFF | requires | info | C | confirm: add QSO_DATE_OFF as next day | Wavelog assumes next day |
| L2-TIME-03 | QSO_DATE_OFF present without TIME_OFF | requires | warning | P | suggest | Verify |
| L2-TIME-04 | TIME_ON present without QSO_DATE, or the reverse | iff | warning | C | suggest | Wavelog silently defaults a missing time to 00:00:00 |

### 4.5 Station identity

| ID | Rule | Construct | Sev | Prov | Fix | Notes |
|---|---|---|---|---|---|---|
| L2-STN-01 | CALL differs from STATION_CALLSIGN | consistent | warning | C | suggest | Club Log silently drops these |
| L2-STN-02 | STATION_CALLSIGN matches station context callsign | consistent | warning | C | suggest | Needs station context (L2-FR-21) |
| L2-STN-03 | MY_GRIDSQUARE matches station context locator | consistent | warning | C | suggest | Needs station context |
| L2-STN-04 | QSO_DATE within station context date range | consistent | warning | C | suggest | Needs station context |

### 4.6 Special-interest and reference fields

| ID | Rule | Construct | Sev | Prov | Fix | Notes |
|---|---|---|---|---|---|---|
| L2-SIG-01 | SIG_INFO requires SIG | requires | warning | P | suggest | |
| L2-SIG-02 | MY_SIG_INFO requires MY_SIG | requires | warning | P | suggest | |
| L2-SIG-03 | MY_POTA_REF agrees with MY_SIG_INFO when MY_SIG=POTA | consistent | warning | C | confirm | Multi-park lists compared as sets |
| L2-SIG-04 | POTA_REF agrees with SIG_INFO when SIG=POTA | consistent | warning | C | confirm | |

### 4.7 QSL status fields

| ID | Rule | Construct | Sev | Prov | Fix | Notes |
|---|---|---|---|---|---|---|
| L2-QSL-01 | A QSL date field is only meaningful with the matching status value (QSLRDATE with QSL_RCVD, QSLSDATE with QSL_SENT, and the LOTW_, EQSL_ and other service equivalents) | requires | warning | P | suggest | One rule family, one ID suffix per pair. Allowed status values per field to be taken from the spec text. Verify |
| L2-QSL-02 | QSL_RCVD_VIA / QSL_SENT_VIA present without the matching status | requires | info | P | suggest | Verify |

### 4.8 Format-conditional and structural

| ID | Rule | Construct | Sev | Prov | Fix | Notes |
|---|---|---|---|---|---|---|
| L2-INTL-01 | An `_INTL` field appears in an ADI file | forbids | error | P | suggest: convert file to ADX, or transliterate | International fields are ADX-only |
| L2-INTL-02 | In ADX, an `_INTL` field and its base field both present but unrelated | consistent | info | C | none | Heuristic; off by default |
| L2-REC-01 | The same field appears more than once in a record | forbids | error | P | confirm: keep last | Not checkable by the official XSD. Verify wording |

## 5. Non-functional requirements

- **L2-NF-01** Traceability: a generated report shall list every rule with its provenance and citation, and flag any rule with an empty citation.
- **L2-NF-02** The layer 2 engine shall have no dependency on the editor plugin; it is a library used by the plugin, CLI and MCP server.
- **L2-NF-03** Linting shall not block the editor UI. Records shall be evaluated incrementally so that an edit re-evaluates only the affected record. Throughput target: to be set after profiling a representative large log.
- **L2-NF-04** Adding a rule for a new ADIF version shall not require changes to engine code when the rule fits the constructs in 3.2.
- **L2-NF-05** False positives are tracked as defects. Each release shall be run against the ADIF group's test QSO files and a corpus of real exports, and the count of diagnostics by rule compared with the previous release.

## 6. Acceptance criteria

1. Every rule in section 4 has a filled citation, or is explicitly deferred with a reason.
2. Every rule has passing and failing fixtures, and the fixtures pass in both `received` and `exported` directions where the rule applies to both.
3. The ADIF group's test QSO files produce zero layer 2 errors in `received` direction.
4. Converting an ADI fixture to ADX and back yields the same layer 2 diagnostics, apart from L2-INTL rules.
5. A record with one invalid DXCC value yields one diagnostic, not a cascade (L2-FR-31).
6. With no station context supplied, L2-STN-02 to L2-STN-04 report `not evaluated`.
7. A Ham2K PoLo park-to-park export and a zLog export lint with no layer 2 errors.

## 7. Open questions

1. Should L2-BAND-01 be an error or a warning? The band table gives ranges, but the spec does not say in so many words that FREQ and BAND must agree.
2. Should the SAT rules stay at warning by default given how uniformly destinations enforce them, or default to error?
3. Does a zero-length field count as present for `forbids` rules? This draft says no (section 2).
4. Rule file format: YAML, JSON, or an embedded DSL? Affects L2-NF-04 and how third parties contribute rules.
5. Where do STATION_CALLSIGN | OPERATOR and the five-field core live: a built-in "generic QSO" profile in layer 3, or layer 2 at info severity?
6. Unverified destination behaviors that affect profile severities: eQSL's satellite handling, QRZ's failure reasons, and whether pota.app reads MY_POTA_REF / POTA_REF.

## 8. References

- ADIF 3.1.7 specification: https://adif.org/317/ADIF_317.htm
- ADIF 3.1.6 Resources (minimum fields, XSD limitations, data exports): https://adif.org/316/ADIF_316_Resources.htm
- Destination evidence for all provenance C rules: `adif-destination-requirements.md`
