// The running contest: see RunningContest.h.
#import "Services/RunningContest.h"

#import "Foundation/L10n.h"
#import "Foundation/PluginHost.h"

using namespace adifhost;

namespace runningcontest {

// Settings: contestPreset FD, WFD, SERIAL or DEF; contestDef the defined contest's CONTEST_ID;
// contestId Serial's CONTEST_ID; contestParty a QSO party's; contestSent your exchange.
adif::ContestPreset presetFrom(const std::string &s) {
    return s == "FD" ? adif::ContestPreset::FieldDay : s == "WFD" ? adif::ContestPreset::WinterFieldDay
                     : s == "SERIAL"                 ? adif::ContestPreset::Serial
                     : s == "DEF"                    ? adif::ContestPreset::Defined
                                                     : adif::ContestPreset::None;
}

bool isParty(const adif::ContestSetup &s) { return s.preset == adif::ContestPreset::Defined && s.contestId == "QSO-PARTY"; }

adif::ContestSetup setup() {
    adif::ContestSetup s;
    if (!settings::contestActive.get()) return s;
    s.preset = presetFrom(settings::contestPreset.get());
    s.sent = settings::contestSent.get();
    s.contestId = (s.preset == adif::ContestPreset::Defined ? settings::contestDef : settings::contestId).get();
    if (s.preset == adif::ContestPreset::Defined) s.partyId = settings::contestParty.get();
    return s;
}

std::string label() {
    adif::ContestSetup s = setup();
    if (s.preset == adif::ContestPreset::None) return "";
    std::string out = adif::contestName(s);
    if (s.preset == adif::ContestPreset::Serial) return out + (s.contestId.empty() ? "" : " (" + s.contestId + ")");
    if (isParty(s)) out += " (" + s.partyId + ")";
    return s.sent.find_first_not_of(" ") == std::string::npos ? out : out + ", " + trf("sending {exchange}", {{"exchange", s.sent}});
}

}  // namespace runningcontest
