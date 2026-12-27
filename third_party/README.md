# Third-party files

These files are vendored unchanged. The host's headers are only `#include`d: nothing from the host
application is linked into the plugin. SGP4 is compiled into it.

| File | Source | Version | License |
|---|---|---|---|
| `nextpad/NppPluginInterfaceMac.h` | [nextpad-plus-plus-macos](https://github.com/nextpad-plus-plus/nextpad-plus-plus-macos) `src/` | commit `d50c226` (2026-10-06) | GPL-3.0 |
| `scintilla/include/Scintilla.h`, `Sci_Position.h` | the same repository, `scintilla/include/` | Scintilla 5.6.0 | `scintilla/License.txt` |
| `sgp4/SGP4.cpp`, `SGP4.h` | [fundamentals-of-astrodynamics](https://github.com/CelesTrak/fundamentals-of-astrodynamics) `software/cpp/SGP4/SGP4/` (Vallado, Crawford, Hujsak and Kelso, AIAA 2006-6753) | SGP4 Version 2025-12-30 | released without restriction: `sgp4/NOTICE` |

The plugin was tested against the installed Nextpad++ 1.1.2. If a later Nextpad++
changes the plugin header, copy the new header here and rebuild.
