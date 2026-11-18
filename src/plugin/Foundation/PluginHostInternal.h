// What Foundation/PluginHost.mm shares with the shell, which chooses the ADIF version and follows the spec tables (ADIFLint.mm).
#pragma once

namespace adifhost {

void applySpecVersion();  // the ADIF version the checks follow, as ADIFLint.ini says now

}  // namespace adifhost
