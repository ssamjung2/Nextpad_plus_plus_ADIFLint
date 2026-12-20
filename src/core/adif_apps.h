// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// What other programs on this Mac say about the QSOs and the radio, read only: MacLoggerDX's UDP reports, N1MM Logger+'s
// RadioInfo, and Hamlib's rigctld. No sockets here: Services/Capture.mm and Services/Radio.mm listen and ask. Each program's
// format is in its own documentation, read 2026-11-07, as each section's comment says. ADIF Lint sends rigctld only three get
// commands: it never sets anything on the radio.
#pragma once

#include "adif_capture.h"

#include <string>
#include <string_view>
#include <utility>
#include <vector>

namespace adif {

// MARK: - MacLoggerDX

// MacLoggerDX: dogparksoftware.com/MacLoggerDX Help/mldxfc_script.html (for v6.43 and v6.58b11+, read 2026-11-07). "UDP
// Broadcast" in its Station preferences sends text reports to UDP 9932 (defaults key mldx_udp_port), to the network's broadcast
// address unless broadcast_ip_address names another (127.0.0.1 keeps them on this Mac), every 5 seconds and when the VFO changes,
// a QSO is logged, a spot arrives or a call is looked up. Its examples:
//   Radio Report:RxMHz:24.96400, TxMHz:24.96400, Band:12M, Mode:USB, Power:5
//   Log Report:Call:N2BJ, RxMHz:21.08580, TxMHz:21.08580, Band:15M, Mode:FSK, Power:5, dxcc_num:291,
//     logged_time:2014-12-30 17:33:57 +0000, dxcc_string:United States, city:NEW LENOX, state:IL,
//     first_name:Barry, last_name:COHEN
//   Spot Report:RxMHz:3.50300, TxMHz:3.50300, Band:80M, Mode:CW, Call:EP6T, dxcc_string:Iran, Comment:UP , TNX CARLO , GL
// The page's captured sample is in brackets, "[Radio Report:RxMHz:18.15400, ...]", as fldigi's own parser reads them
// (src/logbook/maclogger.cxx, w1hkj/fldigi: text between '[' and ']', "(null)" as empty, some labels followed by a space).
// Frequencies are MHz. Power's unit isn't documented (watts: inference).

/// A MacLoggerDX report, its values in order.
struct MacLoggerReport {
    std::string kind;  ///< "Log Report", "Radio Report", "Spot Report", "SpotTune", "Rotor Report", "Lookup Report"
    std::vector<std::pair<std::string, std::string>> values;  ///< in order, "(null)" as ""
    /// The value of `key` (case-insensitive), "" when absent.
    const std::string &get(std::string_view key) const;
};
/// Reads one report, with or without its brackets. A value runs to the next ", Key:", so commas inside a value (Spot Report's
/// Comment) are kept. False when it isn't one.
bool parseMacLoggerReport(std::string_view text, MacLoggerReport *out);
/// A Log Report as a QSO: CALL, FREQ (TxMHz) and FREQ_RX (RxMHz when it differs), BAND, MODE and SUBMODE (radioMode's, so FSK
/// and AFSK are RTTY: ADIF has no FSK mode; a token it can't map, as written), TX_PWR, DXCC, COUNTRY, QTH, STATE (a code of up
/// to 3 letters or digits), NAME, and QSO_DATE and TIME_ON from logged_time in UTC, normalised as every captured QSO is. Any
/// other report, or text that isn't one, gives none.
std::vector<CapturedQso> parseMacLoggerDx(std::string_view text);

// MARK: - The radio

/// What a program says of the radio.
struct RadioState {
    long long hz = 0, txHz = 0;  ///< receive and transmit frequency; 0 when not known
    std::string mode, submode;   ///< ADIF; empty when the radio can't say (a data mode such as PKTUSB)
    std::string radio;           ///< its name, when the program gives one
    int ptt = -1;                ///< 1 transmitting, 0 receiving, -1 not known
    /// Whether anything is known: a frequency.
    bool any() const { return hz > 0; }
};
/// A radio's mode token as ADIF (mode, submode): USB and LSB are SSB with that SUBMODE, CWR is CW, RTTYR, FSK and AFSK are
/// RTTY, AMS, SAM, SAL, SAH and the ECSS modes are AM, WFM and NFM are FM; a token that is an ADIF mode (not import-only) or
/// submode keeps its own, a submode with its mode; data tokens (PKTUSB, DIGU, DATA...) and anything else give none.
std::pair<std::string, std::string> radioMode(std::string_view token);
/// "14.074000" from 14074000 Hz (FREQ is in MHz).
std::string mhzText(long long hz);

/// MacLoggerDX's Radio Report (or SpotTune: where it just tuned). False for other reports, and when it gives no frequency.
bool macLoggerRadio(const MacLoggerReport &r, RadioState *out);

// N1MM Logger+: n1mmwp.hamdocs.com/appendices/external-udp-broadcasts/ (2022, read 2026-11-07). <RadioInfo> on UDP 12060,
// every 10 seconds or when it changes: app, StationName, RadioNr, Freq, TXFreq, Mode, mycall, OpCall, IsRunning, ...,
// IsTransmitting (True only when N1MM keyed it), RadioName. "the frequency is exported in units of 10 Hz".

/// N1MM Logger+'s <RadioInfo>. False when the XML isn't one, or gives no frequency.
bool parseN1mmRadioInfo(std::string_view xml, RadioState *out);

// Hamlib rigctld: the Hamlib 4.7.2 man page rigctld(1) (21 June 2026, read 2026-11-07). TCP 4532 by default (-t). A command is a
// letter or a long name after '\'; '+' before it asks for the Extended Response Protocol: the command echoed ("get_freq:"),
// then "Key: value" records, then "RPRT x" (0: success), each ending in '\n'. get_freq gives Frequency in Hz; get_mode Mode
// (USB, LSB, CW, CWR, RTTY, RTTYR, AM, FM, WFM, AMS, PKTLSB, PKTUSB, PKTFM, ECSSUSB, ECSSLSB, FA, SAM, SAL, SAH, DSB) and
// Passband; get_ptt PTT 0 (RX), 1 (TX), 2 (TX mic), 3 (TX data).

/// rigctld: the three questions (get_freq, get_mode, get_ptt), one line each, in the Extended Response Protocol.
std::string rigctldRequest();
/// Its answers so far: how many blocks are complete (their "RPRT x" line arrived); what they said goes into `out`. A block whose
/// RPRT isn't 0 (the backend can't, such as get_ptt on some radios) is skipped.
int parseRigctldReply(std::string_view reply, RadioState *out);

}  // namespace adif
