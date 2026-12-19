// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// QSOs other programs announce over the network or append to a file: the payloads, parsed into ADIF fields; captured QSOs
// written into a log; and Sync Activity's queue of QSOs waiting for their log, kept as an ADIF file. No sockets here:
// Services/Capture.mm listens. Each format is from its program's own source or documentation, as the first section's comment
// says (checked 2026-10-09 and 2026-10-10).
#pragma once

#include "adif_edit.h"
#include "adif_lint.h"
#include "adif_profiles.h"

#include <string>
#include <string_view>
#include <vector>

namespace adif {

// MARK: - Reading what arrives

// Formats (checked 2026-10-09 and 2026-10-10):
//   WSJT-X UDP (WSJT-X, JTDX, JS8Call): Network/NetworkMessage.hpp, github.com/WSJTX/wsjtx
//     967c85a. Big endian; header quint32 magic 0xadbccbda, quint32 schema; then quint32
//     type and utf8 Id. utf8 = quint32 length + bytes (0xffffffff: null). QDateTime =
//     qint64 Julian day, quint32 ms since midnight, quint8 timespec (2: + qint32 offset).
//     Type 5 "QSO Logged": DateTimeOff, DX call, DX grid, quint64 Tx Hz, Mode, Report sent,
//     Report received, Tx power, Comments, Name, DateTimeOn, Operator call, My call,
//     My grid, Exchange sent, Exchange received, ADIF Propagation mode.
//     Type 12 "Logged ADIF": utf8 ADIF text, a valid ADIF file with one record.
//   ADIF over UDP or TCP: WSJT-X's "Secondary UDP Server" (a bare record + " <eor>"),
//     GridTracker logging to N1MM (bare ADIF) or Log4OM ("ADD " + ADIF); fldigi 4.2.05+
//     and HRD QSO Forwarding by second-hand accounts (HRD's format is undocumented).
//   N1MM Logger+ XML (n1mmwp.hamdocs.com, External UDP Broadcasts): <contactinfo>,
//     <contactreplace>, <contactdelete>; rxfreq/txfreq in 10 Hz units; ID a GUID in hex.
//   JS8Call's API (mainwindow.cpp acceptQSO, github.com/js8call/js8call master, read
//     2026-10-10): JSON {"type":"LOG.QSO","value":"<ADIF record>","params":{...}} over UDP
//     or TCP; its N1MM broadcast sends the ADIF record + " <eor>" over UDP.
//   Commands to loggers over TCP, as GridTracker sends them (package.nw/lib/adif.js,
//     gitlab.com/gridtracker.org/gridtracker master, read 2026-10-10): DXKeeper
//     "<command:3>log<parameters:N><CALL:4>K1AB ... <EOR>\r\n"; HRD Logbook
//     "ver\rdb add {CALL="K1AB" FREQ="14074000" ...}\rexit\r", FREQ with its point removed.

/// A QSO another program announced: one to add, or N1MM's replace or delete of one it sent before.
struct CapturedQso {
    /// What the sender asks: add the QSO, or replace or delete the one with the same id.
    enum class Kind { Add, Replace, Delete };
    Kind kind = Kind::Add;  ///< what the sender asks
    std::string source;   ///< "WSJT-X", "N1MM Logger+", "ADIF over UDP"...
    std::string id;       ///< the sender's own id for the QSO (N1MM's GUID), or ""
    FieldList fields;     ///< upper-case names, values as they should be written
    std::string problem;  ///< why it can't be logged (no CALL...), or ""
    int wsjtxType = 0;    ///< 5 or 12 for WSJT-X messages
    std::string client;   ///< WSJT-X: the sender's Id ("WSJT-X", "JTDX", a --rig-name...)
    std::string app;      ///< the application it came from (Settings → Applications, its instance id); "" not known
    std::string pipeline; ///< the Sync pipeline that took it (adif_sync.h), "" none: it goes to Sync Activity's own log
    /// The log it goes into, when a pipeline chose it or it was queued for one; "" Sync Activity's, when it goes in.
    std::string log;
};

/// A WSJT-X message: QSO Logged (5) and Logged ADIF (12) become QSOs; any other type, a QSO Logged without a call, or bytes too
/// short, give none. `*isWsjtx`: the magic number was there.
std::vector<CapturedQso> parseWsjtxMessage(std::string_view bytes, bool *isWsjtx = nullptr);

/// ADIF text: one or more records, a header optional, text before the first '<' ignored ("ADD <call:4>..."), <EOR> in any
/// case. A trailing record without <EOR> is used too. More than 8 MB is refused (none).
std::vector<CapturedQso> parseAdifPayload(std::string_view text, std::string_view source);

/// N1MM Logger+ XML; an ID becomes APP_N1MM_ID so a later replace or delete finds the QSO. A delete's fields are as sent, not
/// normalised.
std::vector<CapturedQso> parseN1mmXml(std::string_view text);

/// JS8Call's JSON API message: LOG.QSO gives its ADIF record; other types give none.
std::vector<CapturedQso> parseJs8Json(std::string_view text);

/// A command sent to a logger over TCP (DXKeeper or HRD form), or plain ADIF.
std::vector<CapturedQso> parseLoggerCommand(std::string_view text);

/// Whatever arrived, told by its first bytes: WSJT-X binary, JS8Call JSON, N1MM XML, a logger command, a MacLoggerDX report
/// (only a Log Report is a QSO) or ADIF (named `sourceHint`).
std::vector<CapturedQso> parseCapture(std::string_view bytes, std::string_view sourceHint);

/// What a logger expects: names upper case, CALL, STATION_CALLSIGN and OPERATOR upper case, the first value of a field kept,
/// BAND from FREQ when missing, a MODE that is really a submode split (FT4 → MFSK + FT4, USB → SSB + USB), dates and times as
/// digits, empty values dropped. Sets `*problem` (translated) when CALL, QSO_DATE, TIME_ON, MODE or both BAND and FREQ are
/// missing, else clears it.
void normalizeCaptured(FieldList &fields, std::string *problem);

// MARK: - Writing captured QSOs into a log

/// How a log's records are written.
struct CaptureFormat {
    std::string eol = "\n";                     ///< the log's line end
    LengthUnit unit = LengthUnit::Characters;   ///< how its lengths count
    bool utf8 = true;                           ///< its text is UTF-8
    std::string programVersion, timestamp;  ///< for the header of a new log
};
/// What became of a captured QSO.
enum class CaptureResult { Added, Replaced, Deleted, Duplicate, NotFound };
/// A captured QSO's result, and its record.
struct CaptureOutcome {
    CaptureResult result = CaptureResult::Added;  ///< what became of it
    int record = 0;  ///< the record added, replaced, deleted or already there (1-based)
};

/// Why records can't be added to this log ("" when they can): broken structure, a record without <EOR>, text that isn't ADIF.
/// Blank text can take them (it gets a header). Translated.
std::string captureRefusal(std::string_view text, const LintResult &r);
/// Applies captured QSOs to a log's text, in order: adds (not a QSO the log already has, as sameQso says: same CALL, band and
/// mode within 2 minutes), and N1MM's replaces and deletes found by APP_N1MM_ID (a replace keeps the record's other fields; one
/// not found is added). False, with `*why`, when the log can't take them; the text is then unchanged.
bool applyCaptured(std::string &text, const std::vector<CapturedQso> &qsos, const CaptureFormat &fmt,
                   std::vector<CaptureOutcome> *outcomes, std::string *why);
/// The one edit turning `before` into `after`: their common start and end are kept, in whole UTF-8 characters.
TextEdit minimalEdit(std::string_view before, std::string_view after);

// MARK: - Sync Activity's queue

/// Sync Activity's queue (QSOs waiting for their log) as an ADIF file: APP_ADIFLINT_ACTION (REPLACE, DELETE),
/// APP_ADIFLINT_SOURCE, _APP, _PIPELINE and _LOG ride along with each record.
std::string queueText(const std::vector<CapturedQso> &qsos, std::string_view programVersion, std::string_view timestamp);
/// The queue read back: the fields queueText added are taken off again into each QSO.
std::vector<CapturedQso> parseQueue(std::string_view text);

// MARK: - WSJT-X messages made

/// A WSJT-X utf8 string (its length, then its bytes), for the tests and for senders.
std::string wsjtxString(std::string_view s);
/// A WSJT-X Logged ADIF message (type 12) from sender `id`.
std::string wsjtxLoggedAdif(std::string_view id, std::string_view adif);
/// A WSJT-X QSO Logged message (type 5) from sender `id`, from ADIF fields (QSO_DATE, TIME_ON...).
std::string wsjtxQsoLogged(std::string_view id, const FieldList &qso);

}  // namespace adif
