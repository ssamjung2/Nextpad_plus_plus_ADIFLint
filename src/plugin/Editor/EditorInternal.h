// What the editor's files share among themselves, from ADIFLint.mm's file scope (see PluginState.h).
#pragma once

#include "adif_lint.h"

#include <string>

namespace pluginstate {

void refreshPanel();  // Editor/RecordPanelGlue.mm; used by Editor/Lint.mm
std::string summary(const adif::LintResult &r);  // Editor/Lint.mm; used by Editor/LintCommands.mm

}  // namespace pluginstate
