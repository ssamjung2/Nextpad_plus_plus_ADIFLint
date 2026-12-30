# Copyright (C) 2026 Andrew Blessing
# SPDX-License-Identifier: GPL-3.0-or-later

# ADIF Lint's build: the core library (plain C++17, no platform code), the ADX and TQSL libraries, the command-line
# checker, the tests and the developer's tools, and the Nextpad++ plugin with its harness (macOS).
#
# See:       CONTRIBUTING.md, "Build" and "Test".
cmake_minimum_required(VERSION 3.20)

# -DADIF_SANITIZE=ON builds the core, CLI and tests with ASan+UBSan for the
# host architecture only, and skips the plugin (it runs inside Nextpad++).
# Architectures must be chosen before project().
option(ADIF_SANITIZE "Build core and tests with AddressSanitizer and UBSan" OFF)
if(NOT ADIF_SANITIZE)
    set(CMAKE_OSX_ARCHITECTURES "arm64;x86_64" CACHE STRING "")
endif()
set(CMAKE_OSX_DEPLOYMENT_TARGET "11.0" CACHE STRING "")

project(ADIFLint VERSION 2.0.0 LANGUAGES CXX OBJCXX)

# Plugin build follows the Nextpad++ porting playbook: universal, macOS 11+,
# ARC, a .dylib named after its plugins/ folder.
set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_OBJCXX_STANDARD 17)
set(CMAKE_CXX_VISIBILITY_PRESET hidden)
set(CMAKE_OBJCXX_VISIBILITY_PRESET hidden)
if(NOT CMAKE_BUILD_TYPE)
    set(CMAKE_BUILD_TYPE Release CACHE STRING "" FORCE)
endif()

if(ADIF_SANITIZE)
    add_compile_options(-fsanitize=address,undefined -fno-omit-frame-pointer -g)
    add_link_options(-fsanitize=address,undefined)
endif()

set(WARNINGS -Wall -Wextra -Wno-unused-parameter)
# Clang checks the /// comments against the declarations they document (CONTRIBUTING.md, "Comments and documentation");
# GCC, which builds the core on Linux, has no such warning.
if(CMAKE_CXX_COMPILER_ID MATCHES "Clang")
    list(APPEND WARNINGS -Wdocumentation)
endif()

# MARK: - Integration catalog
# data/integrations/catalog.json, compiled in. Its schema is catalog.schema.json beside it; adif_integrations.cpp enforces
# the same rules and adif_tests checks the shipped catalog. Editing the catalog reconfigures on the next build.
set(ADIF_CATALOG_SOURCE ${CMAKE_SOURCE_DIR}/data/integrations/catalog.json)
set_property(DIRECTORY APPEND PROPERTY CMAKE_CONFIGURE_DEPENDS ${ADIF_CATALOG_SOURCE})
file(READ ${ADIF_CATALOG_SOURCE} ADIF_CATALOG_JSON)
if(ADIF_CATALOG_JSON MATCHES "\\)ADIFLINTCATALOG\"")
    message(FATAL_ERROR "catalog.json may not contain the raw string's closing delimiter")
endif()
configure_file(src/core/adif_integrations_catalog.cpp.in ${CMAKE_BINARY_DIR}/generated/adif_integrations_catalog.cpp @ONLY)

# MARK: - Core
# The ADIF tables, the checker and every feature's logic, in plain C++17 with no platform code (zlib and SQLite only).
add_library(adif_core STATIC
    src/core/adif_spec.cpp
    src/core/adif_json.cpp
    src/core/adif_integrations.cpp
    src/core/adif_services.cpp
    src/core/adif_applications.cpp
    src/core/adif_db.cpp
    src/core/adif_sync.cpp
    src/core/adif_spec_update.cpp
    src/core/adif_apps.cpp
    ${CMAKE_BINARY_DIR}/generated/adif_integrations_catalog.cpp
    src/core/adif_layout.cpp
    src/core/adif_settings.cpp
    src/core/adif_chase.cpp
    src/core/adif_outlines.cpp
    src/core/adif_spec_tables.cpp
    src/core/adif_lint.cpp
    src/core/adif_rules.cpp
    src/core/adif_edit.cpp
    src/core/adif_enrich.cpp
    src/core/adif_tools.cpp
    src/core/adif_upload.cpp
    src/core/adif_import.cpp
    src/core/adif_geo.cpp
    src/core/adif_place.cpp
    src/core/adif_viewport.cpp
    src/core/adif_facts.cpp
    src/core/adif_stats.cpp
    src/core/adif_country.cpp
    src/core/adif_programs.cpp
    src/core/adif_formats.cpp
    src/core/adif_profiles.cpp
    src/core/adif_capture.cpp
    src/core/adif_compare.cpp
    src/core/adif_qsl.cpp
    src/core/adif_contest.cpp
    src/core/adif_labels.cpp
    src/core/adif_world.cpp
    src/core/adif_logcounts.cpp
    src/core/adif_logfilter.cpp
    src/core/adif_world_data.cpp
    src/core/adif_overlays_data.cpp
    src/core/adif_palette.cpp
    src/core/adif_detail.cpp
    src/core/adif_parks.cpp
    src/core/adif_beacons.cpp
    src/core/adif_flags.cpp
    src/core/adif_needs.cpp
    src/core/adif_hunt.cpp
    src/core/adif_qsoform.cpp
    src/core/adif_worked.cpp
    src/core/adif_reference.cpp
    src/core/adif_regions.cpp
    src/core/adif_solar.cpp
    src/core/adif_sun.cpp
    src/core/adif_projection.cpp
    src/core/adif_pmtiles.cpp
    src/core/adif_mvt.cpp
    src/core/adif_i18n.cpp
    src/core/adif_aids.cpp
    src/core/adif_scripts.cpp
    src/core/adif_spots.cpp
    src/core/adif_satellites.cpp
    src/core/adif_satcoach.cpp)
target_include_directories(adif_core PUBLIC src/core)
# SGP4, Vallado's code vendored unchanged (third_party/sgp4): its own warnings are left alone, and only adif_satellites.cpp sees it.
target_sources(adif_core PRIVATE third_party/sgp4/SGP4.cpp)
set_source_files_properties(third_party/sgp4/SGP4.cpp PROPERTIES COMPILE_OPTIONS "-w")
set_source_files_properties(src/core/adif_satellites.cpp PROPERTIES INCLUDE_DIRECTORIES "${CMAKE_SOURCE_DIR}/third_party/sgp4")
find_package(ZLIB REQUIRED)  # macOS ships it; gzip in PMTiles map files
target_link_libraries(adif_core PUBLIC ZLIB::ZLIB sqlite3)  # SQLite: the system library (the local database, adif_db.h)
target_compile_options(adif_core PRIVATE ${WARNINGS})
set_target_properties(adif_core PROPERTIES POSITION_INDEPENDENT_CODE ON)

# MARK: - ADX
# XML well-formedness and the published XML Schemas, through libxml2 (which macOS ships).
add_library(adif_adx STATIC src/core/adif_adx.cpp src/core/adif_adx_schemas.cpp)
find_package(LibXml2 REQUIRED)
target_link_libraries(adif_adx PUBLIC adif_core PRIVATE LibXml2::LibXml2)
target_compile_options(adif_adx PRIVATE ${WARNINGS})
set_target_properties(adif_adx PROPERTIES POSITION_INDEPENDENT_CODE ON)

# MARK: - TQSL
# Its certificates, and whether a passphrase unlocks one's key (CommonCrypto, in libSystem).
add_library(adif_tqsl STATIC src/core/adif_tqsl.cpp)
target_link_libraries(adif_tqsl PUBLIC adif_core)
target_compile_options(adif_tqsl PRIVATE ${WARNINGS})
set_target_properties(adif_tqsl PROPERTIES POSITION_INDEPENDENT_CODE ON)

# MARK: - Generated sources
# Regenerate the tables after replacing spec/adif-3.1.8/all.json or spec/adif-history.json,
# and the built-in schemas after adding one to spec/adx/ (and its hash to spec/adx/SOURCE.md).
find_package(Python3 COMPONENTS Interpreter)
if(Python3_FOUND)
    add_custom_target(regen-spec
        COMMAND ${Python3_EXECUTABLE} ${CMAKE_SOURCE_DIR}/tools/gen_spec_tables.py
        WORKING_DIRECTORY ${CMAKE_SOURCE_DIR}
        COMMENT "Generating src/core/adif_spec_tables.cpp from the ADIF JSON export and history")
    add_custom_target(regen-adx
        COMMAND ${Python3_EXECUTABLE} -I ${CMAKE_SOURCE_DIR}/tools/gen_adx_schemas.py
        WORKING_DIRECTORY ${CMAKE_SOURCE_DIR}
        COMMENT "Generating src/core/adif_adx_schemas.cpp from spec/adx")
endif()

# MARK: - Command-line checker
# Target name differs from ADIFLint (the plugin) by more than case: macOS
# volumes are usually case-insensitive and CMake's per-target dirs would collide.
add_executable(adiflint_cli src/cli/adiflint_main.cpp)
set_target_properties(adiflint_cli PROPERTIES OUTPUT_NAME adiflint)
target_link_libraries(adiflint_cli PRIVATE adif_adx)  # and adif_core, through it
target_compile_options(adiflint_cli PRIVATE ${WARNINGS})

# MARK: - Tests
enable_testing()
set(OFFICIAL_ADI ${CMAKE_SOURCE_DIR}/tests/fixtures/ADIF_318_test_QSOs_2026_10_12.adi)
add_executable(adif_tests tests/adif_tests.cpp)
target_link_libraries(adif_tests PRIVATE adif_core)
target_compile_definitions(adif_tests PRIVATE ADIFLINT_SOURCE_DIR="${CMAKE_SOURCE_DIR}")
target_compile_options(adif_tests PRIVATE ${WARNINGS})
add_test(NAME adif_tests COMMAND adif_tests ${OFFICIAL_ADI} ${CMAKE_SOURCE_DIR}/data/cty.csv ${CMAKE_SOURCE_DIR}/data/map-detail.bin)

# ADX: the official ADX test file, every built-in schema, and the schemas against the ADI rules.
set(OFFICIAL_ADX ${CMAKE_SOURCE_DIR}/tests/fixtures/ADIF_318_test_QSOs_2026_10_12.adx)
add_executable(adx_tests tests/adx_tests.cpp)
target_link_libraries(adx_tests PRIVATE adif_adx)
target_compile_options(adx_tests PRIVATE ${WARNINGS})
add_test(NAME adx_tests COMMAND adx_tests ${OFFICIAL_ADX})

# Every rule in src/core/adif_rules.cpp, broken and kept, as ADI and as ADX; and docs/RULES.md, made from them.
add_executable(conformance_tests tests/conformance_tests.cpp)
target_link_libraries(conformance_tests PRIVATE adif_adx)
target_compile_options(conformance_tests PRIVATE ${WARNINGS})
add_test(NAME conformance COMMAND conformance_tests ${CMAKE_SOURCE_DIR}/tests/conformance/rules.cases --doc ${CMAKE_SOURCE_DIR}/docs/RULES.md)

# TQSL certificates and passphrases, with keys made in memory by the Security framework.
add_executable(tqsl_tests tests/tqsl_tests.mm)
target_link_libraries(tqsl_tests PRIVATE adif_tqsl "-framework Foundation" "-framework Security")
target_compile_options(tqsl_tests PRIVATE ${WARNINGS} -fobjc-arc)
add_test(NAME tqsl_tests COMMAND tqsl_tests)

# Mutation fuzz and worst-case timing for the validators and every parser of downloaded or received text.
add_executable(fuzz_smoke tests/fuzz_smoke.cpp)
target_link_libraries(fuzz_smoke PRIVATE adif_adx)  # and adif_core, through it
target_compile_options(fuzz_smoke PRIVATE ${WARNINGS})
add_test(NAME fuzz_smoke COMMAND fuzz_smoke ${OFFICIAL_ADI} 1000 ${OFFICIAL_ADX})

# A developer's tool for the Map's PMTiles code (not installed): show a file, list a tile's layers, extract a box from a
# remote archive, or write the tests' stand-in Map detail.
add_executable(pmtiles_dev tools/pmtiles_dev.cpp)
target_link_libraries(pmtiles_dev PRIVATE adif_core)
target_compile_options(pmtiles_dev PRIVATE ${WARNINGS})

add_test(NAME adiflint_official COMMAND adiflint_cli --quiet ${OFFICIAL_ADI})
add_test(NAME adiflint_official_adx COMMAND adiflint_cli --quiet ${OFFICIAL_ADX})
# The language tables parse, every key is still in the sources, every table has the same keys, no source uses a retired
# string (data/lang-retired.json), and placeholders and plurals match.
find_program(PYTHON3 python3)
if(PYTHON3)
    add_test(NAME lang_check COMMAND ${PYTHON3} -I ${CMAKE_SOURCE_DIR}/tools/extract_strings.py --check)
    # The plugin's layers (a file imports only those below it), the one way to write to the log, every setting read and
    # written through its declaration, no retired name, and every request through Network.mm's sessions
    # (tools/check_layers.py; docs/WINDOWING_ARCHITECTURE.md, sections 10.3, 10.5 and 10.7).
    add_test(NAME layer_check COMMAND ${PYTHON3} -I ${CMAKE_SOURCE_DIR}/tools/check_layers.py)
    # The comments standard where a tool can see it: the licence lines and a block at every file's top, no banners, no
    # history of the work (tools/check_comments.py; CONTRIBUTING.md, "Comments and documentation").
    add_test(NAME comment_check COMMAND ${PYTHON3} -I ${CMAKE_SOURCE_DIR}/tools/check_comments.py)
endif()
add_test(NAME adiflint_tools COMMAND sh ${CMAKE_SOURCE_DIR}/tests/cli_tools.sh $<TARGET_FILE:adiflint_cli> ${OFFICIAL_ADI}
         ${CMAKE_BINARY_DIR}/cli_tools)
# lang_layout's scripts against stand-in harnesses: a harness that can't load the plugin, stops part-way or crashes fails it.
add_test(NAME lang_scripts COMMAND sh ${CMAKE_SOURCE_DIR}/tests/lang_scripts.sh ${CMAKE_BINARY_DIR}/lang_scripts)

# MARK: - Nextpad++ plugin
if(NOT ADIF_SANITIZE)
    add_library(ADIFLint SHARED
        src/plugin/ADIFLint.mm
        src/plugin/Editor/Autocomplete.mm
        src/plugin/Editor/Lint.mm
        src/plugin/Editor/LintCommands.mm
        src/plugin/Editor/RecordPanel.mm
        src/plugin/Editor/RecordPanelGlue.mm
        src/plugin/Foundation/Chores.mm
        src/plugin/Foundation/Clipboard.mm
        src/plugin/Foundation/Files.mm
        src/plugin/Foundation/L10n.mm
        src/plugin/Foundation/MainThread.mm
        src/plugin/Foundation/Network.mm
        src/plugin/Foundation/Observe.mm
        src/plugin/Foundation/PluginHost.mm
        src/plugin/Foundation/SettingChanged.mm
        src/plugin/Foundation/Signposts.mm
        src/plugin/Foundation/Strings.mm
        src/plugin/Foundation/Timers.mm
        src/plugin/Panels/Clocks/Clocks.mm
        src/plugin/Panels/LogTable/LogTable.mm
        src/plugin/Panels/LogTable/LogTableEditing.mm
        src/plugin/Panels/LogTable/LogbookToolbar.mm
        src/plugin/Panels/LogTable/LogFilterBar.mm
        src/plugin/Panels/LogTable/LogbookAwards.mm
        src/plugin/Panels/LogTable/LogbookPanels.mm
        src/plugin/Panels/LogTable/LogbookSummary.mm
        src/plugin/Panels/LogTable/LogbookRows.mm
        src/plugin/Panels/LogTable/LogbookFiles.mm
        src/plugin/Panels/Map/ContactInHand.mm
        src/plugin/Panels/Map/MapSatellites.mm
        src/plugin/Panels/Map/SatellitePasses.mm
        src/plugin/Panels/Map/Map.mm
        src/plugin/Panels/Map/MapAccessibility.mm
        src/plugin/Panels/Map/MapCommands.mm
        src/plugin/Panels/Map/MapControls.mm
        src/plugin/Panels/Map/MapDisplayMenu.mm
        src/plugin/Panels/Map/MapViews.mm
        src/plugin/Panels/Map/MapExport.mm
        src/plugin/Panels/Map/MapFloatingControls.mm
        src/plugin/Panels/Map/MapFooter.mm
        src/plugin/Panels/Map/MapGesture.mm
        src/plugin/Panels/Map/MapHeader.mm
        src/plugin/Panels/Map/MapLayers.mm
        src/plugin/Panels/Map/MapList.mm
        src/plugin/Panels/Map/MapOsm.mm
        src/plugin/Panels/Map/MapPanes.mm
        src/plugin/Panels/Map/MapPicture.mm
        src/plugin/Panels/Map/MapPropagation.mm
        src/plugin/Panels/Map/MapRelief.mm
        src/plugin/Panels/Map/MapShortcuts.mm
        src/plugin/Panels/Map/MapSidebar.mm
        src/plugin/Panels/Map/MapToolbar.mm
        src/plugin/Panels/Map/MapTurn.mm
        src/plugin/Panels/Map/MapView.mm
        src/plugin/Panels/Map/MapWindow.mm
        src/plugin/Panels/Map/Opportunities.mm
        src/plugin/Panels/Map/ParkFilter.mm
        src/plugin/Panels/Map/PlaceFilters.mm
        src/plugin/Panels/Map/Propagation.mm
        src/plugin/Panels/Map/QuickViews.mm
        src/plugin/Panels/Map/Search.mm
        src/plugin/Panels/Map/SelectedPanel.mm
        src/plugin/Panels/Map/Setups.mm
        src/plugin/Panels/Map/SpotsSection.mm
        src/plugin/Panels/Map/WatchList.mm
        src/plugin/Panels/Map/Workflows.mm
        src/plugin/Panels/Qso/Aids.mm
        src/plugin/Panels/Qso/AidsBlocks.mm
        src/plugin/Panels/Qso/AidsPanel.mm
        src/plugin/Panels/Qso/NewQso.mm
        src/plugin/Panels/Qso/QsoEdit.mm
        src/plugin/Panels/Qso/QsoFieldsWindow.mm
        src/plugin/Panels/Qso/QsoLookup.mm
        src/plugin/Panels/Qso/QsoPanel.mm
        src/plugin/Panels/QsoDetails/QsoDetails.mm
        src/plugin/Panels/Spots/ActivationsSpots.mm
        src/plugin/Panels/StaticMap/StaticMap.mm
        src/plugin/Panels/StaticMap/StaticMapLayers.mm
        src/plugin/Panels/StaticMap/StaticMapView.mm
        src/plugin/Panels/SyncActivity/SyncActivity.mm
        src/plugin/PanelTable.mm
        src/plugin/Services/AidScripts.mm
        src/plugin/Services/Applications.mm
        src/plugin/Services/AwardSites.mm
        src/plugin/Services/Capture.mm
        src/plugin/Services/ChosenQso.mm
        src/plugin/Services/Country.mm
        src/plugin/Services/CurrentQso.mm
        src/plugin/Services/Hunt.mm
        src/plugin/Services/Integrations.mm
        src/plugin/Services/IotaGroups.mm
        src/plugin/Services/LocalDB.mm
        src/plugin/Services/LogsFolder.mm
        src/plugin/Services/LogSpot.mm
        src/plugin/Services/Lookup.mm
        src/plugin/Services/LotwUsers.mm
        src/plugin/Services/MapDetail.mm
        src/plugin/Services/MapDisplay.mm
        src/plugin/Services/Opportunities.mm
        src/plugin/Services/ParkOutlines.mm
        src/plugin/Services/PotaParks.mm
        src/plugin/Services/Radio.mm
        src/plugin/Services/RunningContest.mm
        src/plugin/Services/Shortcuts.mm
        src/plugin/Services/PassAlerts.mm
        src/plugin/Services/Satellites.mm
        src/plugin/Services/Solar.mm
        src/plugin/Services/SpecUpdate.mm
        src/plugin/Services/Spots.mm
        src/plugin/Services/Station.mm
        src/plugin/Services/Sync.mm
        src/plugin/Services/Tqsl.mm
        src/plugin/Services/TqslCertificates.mm
        src/plugin/Settings/Cards/AccountCard.mm
        src/plugin/Settings/Cards/ProfileCard.mm
        src/plugin/Settings/Cards/SourceCard.mm
        src/plugin/Settings/Pages/AccountsPage.mm
        src/plugin/Settings/Pages/ApplicationsPage.mm
        src/plugin/Settings/Pages/DatabasePage.mm
        src/plugin/Settings/Pages/EditorPage.mm
        src/plugin/Settings/Pages/GeneralPage.mm
        src/plugin/Settings/Pages/LintingPage.mm
        src/plugin/Settings/Pages/MapDisplayPage.mm
        src/plugin/Settings/Pages/ReferenceDataPage.mm
        src/plugin/Settings/Pages/SpotSourcesPage.mm
        src/plugin/Settings/Pages/StationPage.mm
        src/plugin/Settings/Pages/SyncPage.mm
        src/plugin/Settings/PageTable.mm
        src/plugin/Settings/Search.mm
        src/plugin/Settings/SectionPanels.mm
        src/plugin/Settings/SettingsPage.mm
        src/plugin/Settings/SettingsWindow.mm
        src/plugin/Settings/StatusSnapshot.mm
        src/plugin/Tools/ActivationTracker.mm
        src/plugin/Tools/Awards.mm
        src/plugin/Tools/BulkEdit.mm
        src/plugin/Tools/CheckLog.mm
        src/plugin/Tools/CompareMerge.mm
        src/plugin/Tools/Contest.mm
        src/plugin/Tools/EnrichLog.mm
        src/plugin/Tools/EnrichLogWindow.mm
        src/plugin/Tools/ExportCabrillo.mm
        src/plugin/Tools/ExportCsv.mm
        src/plugin/Tools/Families.mm
        src/plugin/Tools/ImportCsv.mm
        src/plugin/Tools/Imports.mm
        src/plugin/Tools/Labels.mm
        src/plugin/Tools/LogTools.mm
        src/plugin/Tools/LogToolsShared.mm
        src/plugin/Tools/Organize.mm
        src/plugin/Tools/PotaExport.mm
        src/plugin/Tools/RemoveDuplicates.mm
        src/plugin/Tools/Scripts.mm
        src/plugin/Tools/StartActivation.mm
        src/plugin/Tools/Summary.mm
        src/plugin/Tools/TaskWindow.mm
        src/plugin/Tools/TqslPassphrase.mm
        src/plugin/Tools/Uploads.mm
        src/plugin/Tools/WorkedBefore.mm
        src/plugin/UI/AidsView.mm
        src/plugin/UI/BadgeArt.mm
        src/plugin/UI/BaseMap.mm
        src/plugin/UI/Cards.mm
        src/plugin/UI/Blocks.mm
        src/plugin/UI/Charts.mm
        src/plugin/UI/Controls.mm
        src/plugin/UI/Night.mm
        src/plugin/UI/Pills.mm
        src/plugin/UI/Presenting.mm
        src/plugin/UI/QsoDetailsView.mm
        src/plugin/UI/RecordsTable.mm
        src/plugin/UI/Theme.mm
        src/plugin/UI/ToolPane.mm
        src/plugin/UI/WrapRow.mm
        src/plugin/Windowing/Console.mm
        src/plugin/Windowing/ConsoleFrame.mm
        src/plugin/Windowing/ConsoleToolbar.mm
        src/plugin/Windowing/PanelHost.mm
        src/plugin/Windowing/Panels.mm
        src/plugin/Windowing/OfflineNight.mm
        src/plugin/Windowing/ViewSwitcher.mm
        src/plugin/Windowing/WindowFrames.mm
        src/plugin/Windowing/WindowHost.mm
    )
    target_include_directories(ADIFLint PRIVATE
        src/plugin  # its headers by name from any folder under it (WINDOWING_ARCHITECTURE.md, section 10.4)
        third_party/nextpad
        third_party/scintilla/include)
    target_link_libraries(ADIFLint PRIVATE adif_adx adif_tqsl "-framework Cocoa" "-framework Security"
        "-framework UniformTypeIdentifiers" "-framework UserNotifications" "-framework Network" "-framework CoreImage" "-framework QuartzCore" "-framework Metal")
    target_compile_definitions(ADIFLint PRIVATE ADIFLINT_VERSION="${PROJECT_VERSION}")
    target_compile_options(ADIFLint PRIVATE ${WARNINGS} $<$<COMPILE_LANGUAGE:OBJCXX>:-fobjc-arc>)
    # A method declared in a class's interface and never implemented, or a protocol's required one, fails the build.
    target_compile_options(ADIFLint PRIVATE -Werror=incomplete-implementation -Werror=protocol)
    # The host loads plugins/<Folder>/<Folder>.dylib, so the name must stay ADIFLint.
    set_target_properties(ADIFLint PROPERTIES PREFIX "" SUFFIX ".dylib" OUTPUT_NAME "ADIFLint")
    target_link_options(ADIFLint PRIVATE "-Wl,-current_version,${PROJECT_VERSION}")
    # The country file, the Map's detail and terrain, and the language tables sit next to the dylib, installed or built (the
    # harness loads the built ones).
    add_custom_command(TARGET ADIFLint POST_BUILD
        COMMAND ${CMAKE_COMMAND} -E copy ${CMAKE_SOURCE_DIR}/data/cty.csv $<TARGET_FILE_DIR:ADIFLint>/cty.csv
        COMMAND ${CMAKE_COMMAND} -E copy ${CMAKE_SOURCE_DIR}/data/map-detail.bin $<TARGET_FILE_DIR:ADIFLint>/map-detail.bin
        COMMAND ${CMAKE_COMMAND} -E copy ${CMAKE_SOURCE_DIR}/data/relief.jpg $<TARGET_FILE_DIR:ADIFLint>/relief.jpg
        COMMAND ${CMAKE_COMMAND} -E copy_directory ${CMAKE_SOURCE_DIR}/data/lang $<TARGET_FILE_DIR:ADIFLint>/lang)

    set(PLUGIN_INSTALL_DIR "$ENV{HOME}/Library/Application Support/Nextpad++/plugins/ADIFLint"
        CACHE PATH "Where 'cmake --install' puts the plugin")
    # Copy to a new file, sign it, then rename it over the old one. Overwriting
    # the installed dylib in place could crash a running Nextpad++ that has it
    # mapped; a rename leaves the running copy's file intact until restart.
    # (Nextpad++ disables library validation, so an ad-hoc signature is enough.)
    install(CODE "
        set(dir \"${PLUGIN_INSTALL_DIR}\")
        file(MAKE_DIRECTORY \"\${dir}\")
        execute_process(COMMAND \"${CMAKE_COMMAND}\" -E copy \"$<TARGET_FILE:ADIFLint>\" \"\${dir}/ADIFLint.dylib.new\"
                        RESULT_VARIABLE rc)
        if(NOT rc EQUAL 0)
            message(FATAL_ERROR \"copy failed\")
        endif()
        execute_process(COMMAND codesign --force --sign - \"\${dir}/ADIFLint.dylib.new\")
        file(RENAME \"\${dir}/ADIFLint.dylib.new\" \"\${dir}/ADIFLint.dylib\")
        file(COPY \"${CMAKE_SOURCE_DIR}/data/cty.csv\" \"${CMAKE_SOURCE_DIR}/data/cty-copyright.txt\" \"${CMAKE_SOURCE_DIR}/data/zones-license.txt\" \"${CMAKE_SOURCE_DIR}/data/map-detail.bin\" \"${CMAKE_SOURCE_DIR}/data/relief.jpg\" DESTINATION \"\${dir}\")
        file(COPY \"${CMAKE_SOURCE_DIR}/data/lang\" DESTINATION \"\${dir}\")
        file(GLOB icons \"${CMAKE_SOURCE_DIR}/data/toolbar/*.png\")
        file(COPY \${icons} DESTINATION \"\${dir}\")
        message(STATUS \"Installed \${dir}/ADIFLint.dylib; restart Nextpad++ to load it\")
    ")

    # Drives the built dylib through a simulated host and Scintilla.
    add_executable(host_harness
        tests/harness/Activations.mm
        tests/harness/ActivationsSpots.mm
        tests/harness/Appearances.mm
        tests/harness/CheckLog.mm
        tests/harness/Chores.mm
        tests/harness/Clocks.mm
        tests/harness/ContactOnMap.mm
        tests/harness/Contest.mm
        tests/harness/Editor.mm
        tests/harness/EnrichLog.mm
        tests/harness/Exports.mm
        tests/harness/Fixture/Checks.mm
        tests/harness/Fixture/Clipboard.mm
        tests/harness/Fixture/Host.mm
        tests/harness/Fixture/Logs.mm
        tests/harness/Fixture/Network.mm
        tests/harness/Fixture/Plugin.mm
        tests/harness/Fixture/Settings.mm
        tests/harness/Fixture/Snapshots.mm
        tests/harness/Fixture/Views.mm
        tests/harness/Fixture/Waits.mm
        tests/harness/Fixture/Windows.mm
        tests/harness/Imports.mm
        tests/harness/InteractiveMap/Caches.mm
        tests/harness/InteractiveMap/Docs.mm
        tests/harness/InteractiveMap/DocsWindows.mm
        tests/harness/InteractiveMap/Drawing.mm
        tests/harness/InteractiveMap/Gestures.mm
        tests/harness/InteractiveMap/Layers.mm
        tests/harness/InteractiveMap/Map.mm
        tests/harness/InteractiveMap/MapDetail.mm
        tests/harness/InteractiveMap/Panes.mm
        tests/harness/InteractiveMap/Parks.mm
        tests/harness/InteractiveMap/Picture.mm
        tests/harness/InteractiveMap/Satellites.mm
        tests/harness/InteractiveMap/Spots.mm
        tests/harness/InteractiveMap/Toolbars.mm
        tests/harness/InteractiveMap/Unopened.mm
        tests/harness/InteractiveMap/VoiceOver.mm
        tests/harness/LanguageReport.mm
        tests/harness/LogTable.mm
        tests/harness/LogFilterBar.mm
        tests/harness/LogbookPanels.mm
        tests/harness/LogbookRows.mm
        tests/harness/LogbookFiles.mm
        tests/harness/LogbookActions.mm
        tests/harness/LogTools.mm
        tests/harness/Looks.mm
        tests/harness/main.mm
        tests/harness/MapBenchmark.mm
        tests/harness/MapDisplay.mm
        tests/harness/NewQso.mm
        tests/harness/OfflineMode.mm
        tests/harness/OperatingAids.mm
        tests/harness/OperatingAidsPanel.mm
        tests/harness/OperatingConsole.mm
        tests/harness/PanelHosts.mm
        tests/harness/PanelTable.mm
        tests/harness/WindowViews.mm
        tests/harness/Settings.mm
        tests/harness/Shell.mm
        tests/harness/SyncActivity.mm
        tests/harness/Uploads.mm
        tests/harness/WindowFrames.mm
    )
    target_include_directories(host_harness PRIVATE third_party/nextpad third_party/scintilla/include tests/harness)
    target_link_libraries(host_harness PRIVATE adif_core "-framework Cocoa" "-framework Security" "-framework CoreImage")  # adif_core: the layouts' panel ids
    target_compile_options(host_harness PRIVATE ${WARNINGS} -fobjc-arc)
    add_dependencies(host_harness ADIFLint)
    add_test(NAME host_harness COMMAND host_harness $<TARGET_FILE:ADIFLint> ${CMAKE_SOURCE_DIR}/tests/fixtures/lookup)
    # The same harness, only its checks of the panels in their hosts (controller containment, docs/WINDOWING_ARCHITECTURE.md decision 6):
    # every panel on its own and in the Operating Console, moved and closed every way, and the console holding each through its host.
    add_test(NAME host_harness_containment COMMAND host_harness $<TARGET_FILE:ADIFLint> ${CMAKE_SOURCE_DIR}/tests/fixtures/lookup)
    set_tests_properties(host_harness_containment PROPERTIES ENVIRONMENT ADIFLINT_TEST_CONTAINMENT=1)
    # The same harness, only its checks of what the other panels ask of the Map's spots before the Map has opened (Chasing saved).
    add_test(NAME host_harness_unopened_map COMMAND host_harness $<TARGET_FILE:ADIFLint> ${CMAKE_SOURCE_DIR}/tests/fixtures/lookup)
    set_tests_properties(host_harness_unopened_map PROPERTIES ENVIRONMENT ADIFLINT_TEST_UNOPENED_MAP=1)
    # The same harness, only its checks of layouts a newer build saved (another version): kept as they are, yours restored beside them.
    add_test(NAME host_harness_layout_versions COMMAND host_harness $<TARGET_FILE:ADIFLint> ${CMAKE_SOURCE_DIR}/tests/fixtures/lookup)
    set_tests_properties(host_harness_layout_versions PROPERTIES ENVIRONMENT ADIFLINT_TEST_LAYOUT_VERSIONS=1)
    # Every window where it was left: in one run, then in the next, which the first starts on its own settings.
    add_test(NAME host_harness_window_frames COMMAND host_harness $<TARGET_FILE:ADIFLint> ${CMAKE_SOURCE_DIR}/tests/fixtures/lookup)
    set_tests_properties(host_harness_window_frames PROPERTIES ENVIRONMENT ADIFLINT_TEST_WINDOW_FRAMES=1)
    # The same harness, only its checks of the contact in New QSO on the maps: where it is, as its details come in. The display is kept
    # awake: with it asleep the window server has no new picture of the marker, the only place Night's red shows.
    add_test(NAME host_harness_contact_on_map
             COMMAND caffeinate -u -d -i $<TARGET_FILE:host_harness> $<TARGET_FILE:ADIFLint> ${CMAKE_SOURCE_DIR}/tests/fixtures/lookup)
    set_tests_properties(host_harness_contact_on_map PROPERTIES ENVIRONMENT ADIFLINT_TEST_CONTACT_ON_MAP=1)
    # Every window in every language: no text cut short, no controls overlapping (a few minutes).
    add_test(NAME lang_layout COMMAND sh ${CMAKE_SOURCE_DIR}/tools/lang-layout-check.sh ${CMAKE_BINARY_DIR})
    set_tests_properties(lang_layout PROPERTIES LABELS slow)
endif()
