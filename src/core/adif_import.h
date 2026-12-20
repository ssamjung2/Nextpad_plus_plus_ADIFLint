// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// Import from LoTW, QRZ.com Logbook, eQSL, eQSL.info and DxQSO: the QSOs a site holds for you, matched against the log. A
// QSO the log has gains the site's confirmation and the details that come with it (the fields it lacks, and the statuses
// a confirmation upgrades, as Enrich Log offers them); a QSO the log lacks is added as a new record. Plain C++17: the
// plugin downloads; this reads the download and plans the edits.
//
// Matching:  LoTW's rule (https://lotw.arrl.org/lotw-help/key-concepts/): the same CALL and BAND, start times within 30
//            minutes, and the same mode or mode group (CW, phone, data). Each downloaded QSO matches at most one record and
//            each record at most one downloaded QSO: the same mode first, then the closest time.
#pragma once

#include "adif_edit.h"
#include "adif_enrich.h"
#include "adif_lint.h"

#include <string>
#include <string_view>
#include <utility>
#include <vector>

namespace adif {

/// A site Import reads.
enum class ImportSite { LoTW, QRZLogbook, EQSL, EqslInfo, DxQSO };
/// How many sites there are (ImportSite's values).
constexpr size_t kImportSites = 5;
/// The site's name: "LoTW", "QRZ.com Logbook", "eQSL", "eQSL.info" or "DxQSO" (not translated).
const char *importSiteName(ImportSite s);

/// One QSO from a site's download, from your side of the contact.
struct SiteQso {
    int group = -1;  ///< Its group in the downloaded document.
    std::string call, date, time, band, mode;  ///< What it is matched by (the band from FREQ when it has no BAND).
    bool confirmed = false;  ///< The site confirms it.
    std::vector<std::pair<std::string, std::string>> fields;  ///< The record to add when the log lacks it, in field order.
    /// What a matching record may gain: the confirmation, the upload status and the details the site adds for this QSO.
    FieldMap update;
    std::string problem;  ///< Why it can't be added (no CALL, date, time, band or mode), translated; empty when fine.
    bool addByDefault = true;  ///< False for eQSL InBox records, the other station's: offered, not ticked.
};
/// The download's QSOs, one per record, each value not printable ASCII left out (ADI is ASCII only). `today`
/// (20261007 or 2026-10-07) dates QRZ.com's download status. Each site's records are read as their sources say (checked
/// 2026-10-08 unless another date is given):
///   LoTW lotwreport.adi with qso_qsl=no, qso_withown, qso_mydetail and qso_qsldetail
///     (lotw.arrl.org/lotw-help/developer-query-qsos-qsls/): your uploaded QSOs with QSL_RCVD Y or N, QSLRDATE,
///     APP_LoTW_RXQSO (when LoTW received the upload) and, for a confirmed QSO, the confirming station's DXCC, COUNTRY,
///     CONT, CQZ, ITUZ, IOTA, GRIDSQUARE, VUCC_GRIDS, STATE, CNTY. A non-ADIF mode comes as APP_LoTW_MODE; a submode there
///     is mapped to its mode.
///   QRZ.com Logbook FETCH (www.qrz.com/docs/logbook/QRZLogbookAPI.html, updated 2025-03-07;
///     qrz.com/docs/logbook30/adif-standard): the ADIF you uploaded, with APP_QRZLOG_LOGID, APP_QRZLOG_STATUS
///     (C confirmed, N not confirmed, 2 requested, S seen, R rejected) and APP_QRZLOG_QSLDATE. '_' in a call stands for
///     '/' (observed, not documented).
///   eQSL DownloadInBox (www.eqsl.cc/qslcard/DownloadInBox.txt, revised 2025-10-12): the eQSLs other stations sent you,
///     from their side: CALL is the sender, RST_SENT their report to you; EQSL_QSL_RCVD Y, EQSL_QSLRDATE, GRIDSQUARE when
///     4 or more characters. eQSL warns that the InBox is not your station log.
///   eQSL.info GET /adif/export (www.eqsl.info, "eQSL Public API", read 2026-11-07): your QSOs as a .adi file, filtered by
///     band, mode, since and until (YYYY-MM-DD). Which fields it writes, and whether confirmations are among them, isn't
///     documented: a new record is the QSO as exported (without eQSL.info's own APP_ fields), and a QSO the log has is
///     marked as on eQSL.info (APP_ADIFLINT_EQSLINFO_QSO_UPLOAD_STATUS Y); no confirmation is read from it.
///   DxQSO GET /logbook/download?format=adif (dxqso.org/developers, read 2026-11-07): your DxQSO log, its pages joined
///     (adif::services::dxqsoPageRecords). Its fields, and whether the LoTW and QRZ.com confirmations DxQSO collects come
///     with them, aren't documented: a new record is the QSO as exported (without any APP_DXQSO_ fields), and a QSO the
///     log has is marked as in DxQSO (APP_ADIFLINT_DXQSO_QSO_UPLOAD_STATUS Y); no confirmation is read from it.
std::vector<SiteQso> siteQsos(ImportSite site, std::string_view text, const DocModel &m, std::string_view today);

/// What Import plans for one downloaded QSO.
struct ImportItem {
    /// Add: the log lacks it; Update: a record matches and gains something; InLog: a record matches and gains nothing.
    enum class Kind { Add, Update, InLog };
    Kind kind = Kind::Add;              ///< What happens to it.
    size_t qso = 0;                     ///< Its index in the SiteQso list.
    int group = -1;                     ///< The matching record's group (Update, InLog).
    int record = 0;                     ///< Its record number, from 1.
    std::vector<EnrichChange> changes;  ///< Update: what the record gains.
};
/// One item per downloaded QSO, in the download's order, each matched to a record of the log by the rule above.
std::vector<ImportItem> planImport(std::string_view logText, const DocModel &log, const std::vector<SiteQso> &qsos,
                                   ImportSite site);

/// The new records for the QSOs at these indexes, built in the log's layout and joined for appendRecord() (a blank line
/// between them in the one-field-per-line layout).
std::string importedRecords(const std::vector<SiteQso> &qsos, const std::vector<size_t> &which, Layout layout,
                            std::string_view eol, LengthUnit unit, bool utf8);

}  // namespace adif
