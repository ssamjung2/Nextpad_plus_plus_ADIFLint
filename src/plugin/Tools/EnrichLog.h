// Enrich Log: its menu command, and what its window follows (the active document, the accounts in Settings).
#pragma once

namespace enrichlog {

void cmdEnrich();  // Enrich Log...
void documentActivated();  // another document became active: the window names it, unless its lookups are running
void accountChanged(long changed);  // a credential saved or removed in Settings for a source (an ADIFSource): the window follows

}  // namespace enrichlog
