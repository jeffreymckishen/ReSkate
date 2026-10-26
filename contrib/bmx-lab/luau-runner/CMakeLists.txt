cmake_minimum_required(VERSION 3.24)
project(ReSkateBmxLuauRunner LANGUAGES CXX)

# Runs the BMX plugin's pure Lua suites on the vendored Luau alone. It builds no SDK target and reads
# no shared build output, so it can run while the main tree is mid-build or broken. The static
# runtime keeps the test executable runnable without a Visual Studio environment on PATH.
set(CMAKE_MSVC_RUNTIME_LIBRARY "MultiThreaded$<$<CONFIG:Debug>:Debug>")

# What the runner reads, as cache paths, so it builds from any ReSkate checkout and from the mod's own
# repository. Each defaults to this checkout's folder. Pass absolute paths: CMake turns a relative path
# given as -D<name>=<path> into an absolute one from the folder cmake runs in, before this file sees it,
# and only a value that is still relative here (-D<name>:PATH=<path>, for one) is taken from this folder.
# From ReSkate it needs only the Luau sources, which must match the checkout's External/manifest.json.
get_filename_component(luau_runner_default_root "${CMAKE_CURRENT_SOURCE_DIR}/../../.." ABSOLUTE)
set(RESKATE_SOURCE_DIR "${luau_runner_default_root}" CACHE PATH
    "ReSkate checkout whose External/luau the runner compiles, checked against its External/manifest.json")
set(BMX_PLUGIN_DIR "${CMAKE_CURRENT_SOURCE_DIR}/../bmx-plugin" CACHE PATH
    "The BMX plugin folder: its reskate-plugin.json and the plugin/ modules the suites test")
set(BMX_TEST_DATA_DIR "${CMAKE_CURRENT_SOURCE_DIR}/../test-data" CACHE PATH
    "The native reference rows ../oracle-freeze froze for the oracle suites")
set(BMX_LAB_DIR "${CMAKE_CURRENT_SOURCE_DIR}/.." CACHE PATH
    "The folder holding the lab trials and observers, whose own suites run through packages")
get_filename_component(luau_runner_source_root "${RESKATE_SOURCE_DIR}" ABSOLUTE BASE_DIR "${CMAKE_CURRENT_SOURCE_DIR}")
get_filename_component(luau_runner_plugin_root "${BMX_PLUGIN_DIR}" ABSOLUTE BASE_DIR "${CMAKE_CURRENT_SOURCE_DIR}")
get_filename_component(luau_runner_test_data "${BMX_TEST_DATA_DIR}" ABSOLUTE BASE_DIR "${CMAKE_CURRENT_SOURCE_DIR}")
get_filename_component(luau_runner_lab "${BMX_LAB_DIR}" ABSOLUTE BASE_DIR "${CMAKE_CURRENT_SOURCE_DIR}")
set(luau_runner_luau "${luau_runner_source_root}/External/luau")
set(luau_runner_manifest "${luau_runner_source_root}/External/manifest.json")
set(luau_runner_plugin "${luau_runner_plugin_root}/plugin")
if(NOT IS_DIRECTORY "${luau_runner_luau}" OR NOT EXISTS "${luau_runner_manifest}")
    message(FATAL_ERROR "RESKATE_SOURCE_DIR (${luau_runner_source_root}) is not a ReSkate checkout: it has no "
        "External/luau or no External/manifest.json. Pass -DRESKATE_SOURCE_DIR=<a ReSkate checkout>.")
endif()
if(NOT EXISTS "${luau_runner_plugin_root}/reskate-plugin.json" OR NOT IS_DIRECTORY "${luau_runner_plugin}")
    message(FATAL_ERROR "BMX_PLUGIN_DIR (${luau_runner_plugin_root}) is not the BMX plugin folder: it has no "
        "reskate-plugin.json or no plugin/ folder. Pass -DBMX_PLUGIN_DIR=<the folder holding reskate-plugin.json>.")
endif()
if(NOT IS_DIRECTORY "${luau_runner_test_data}")
    message(FATAL_ERROR "BMX_TEST_DATA_DIR (${luau_runner_test_data}) does not exist. Pass -DBMX_TEST_DATA_DIR=<the "
        "folder of the frozen oracle rows>; contrib/bmx-lab/test-data/README.md says what belongs there.")
endif()
foreach(luau_runner_lab_folder equipment-interruption-trial stationary-anchor-observer)
    if(NOT IS_DIRECTORY "${luau_runner_lab}/${luau_runner_lab_folder}/plugin")
        message(FATAL_ERROR "BMX_LAB_DIR (${luau_runner_lab}) has no ${luau_runner_lab_folder}/plugin. Pass "
            "-DBMX_LAB_DIR=<the folder holding the lab trials>.")
    endif()
endforeach()

# The Luau compiled here must be the pinned one, so the suites run on the VM the Host runs: every
# file External/manifest.json lists for luau, byte for byte (its local patch hash where it declares
# one), and no file in the five compiled parts that the manifest does not list.
file(READ "${luau_runner_manifest}" luau_runner_manifest_text)
string(JSON luau_runner_luau_commit ERROR_VARIABLE luau_runner_json_error GET "${luau_runner_manifest_text}" luau commit)
if(NOT luau_runner_json_error)
    string(JSON luau_runner_luau_count ERROR_VARIABLE luau_runner_json_error LENGTH "${luau_runner_manifest_text}" luau files)
endif()
if(luau_runner_json_error OR NOT luau_runner_luau_count GREATER 0)
    message(FATAL_ERROR "${luau_runner_manifest} has no luau commit and files list to check External/luau against: "
        "${luau_runner_json_error}")
endif()
math(EXPR luau_runner_luau_last "${luau_runner_luau_count} - 1")
set(luau_runner_luau_listed "")
set(luau_runner_luau_problems "")
foreach(luau_runner_index RANGE ${luau_runner_luau_last})
    string(JSON luau_runner_name MEMBER "${luau_runner_manifest_text}" luau files ${luau_runner_index})
    string(JSON luau_runner_expected GET "${luau_runner_manifest_text}" luau files "${luau_runner_name}")
    string(JSON luau_runner_patched ERROR_VARIABLE luau_runner_unpatched GET "${luau_runner_manifest_text}"
        luau local_patches "${luau_runner_name}" sha256)
    if(NOT luau_runner_unpatched)
        set(luau_runner_expected "${luau_runner_patched}")
    endif()
    list(APPEND luau_runner_luau_listed "${luau_runner_name}")
    if(NOT EXISTS "${luau_runner_luau}/${luau_runner_name}")
        list(APPEND luau_runner_luau_problems "missing ${luau_runner_name}")
    else()
        file(SHA256 "${luau_runner_luau}/${luau_runner_name}" luau_runner_actual)
        if(NOT luau_runner_actual STREQUAL luau_runner_expected)
            list(APPEND luau_runner_luau_problems "changed ${luau_runner_name}")
        endif()
        set_property(DIRECTORY APPEND PROPERTY CMAKE_CONFIGURE_DEPENDS "${luau_runner_luau}/${luau_runner_name}")
    endif()
endforeach()
file(GLOB_RECURSE luau_runner_luau_present RELATIVE "${luau_runner_luau}" LIST_DIRECTORIES false
    "${luau_runner_luau}/Common/*" "${luau_runner_luau}/Ast/*" "${luau_runner_luau}/Bytecode/*"
    "${luau_runner_luau}/Compiler/*" "${luau_runner_luau}/VM/*")
foreach(luau_runner_name IN LISTS luau_runner_luau_present)
    if(NOT luau_runner_name IN_LIST luau_runner_luau_listed)
        list(APPEND luau_runner_luau_problems "not in the manifest: ${luau_runner_name}")
    endif()
endforeach()
if(luau_runner_luau_problems)
    list(JOIN luau_runner_luau_problems "\n  " luau_runner_luau_report)
    message(FATAL_ERROR "External/luau in ${luau_runner_source_root} does not match its External/manifest.json "
        "(luau ${luau_runner_luau_commit}):\n  ${luau_runner_luau_report}")
endif()
set_property(DIRECTORY APPEND PROPERTY CMAKE_CONFIGURE_DEPENDS "${luau_runner_manifest}")
message(STATUS "BMX Lua runner: Luau ${luau_runner_luau_commit} from ${luau_runner_source_root}, "
    "${luau_runner_luau_count} files match External/manifest.json; plugin ${luau_runner_plugin_root}")

set(luau_runner_qualified "${CMAKE_CURRENT_BINARY_DIR}/qualified-plugin")
# Composed suites (suites/) and the native reference rows frozen by ../oracle-freeze (BMX_TEST_DATA_DIR).
# Neither is part of the plugin, and the shipped plugin needs neither.
set(luau_runner_suite_dir "${CMAKE_CURRENT_SOURCE_DIR}/suites")
set(luau_runner_packages "${CMAKE_CURRENT_BINARY_DIR}/packages")

# The same five parts as cmake/Dependencies.cmake, compiled into this build tree only: no CodeGen,
# Analysis, CLI or Require. The vendored sources keep their own warning level, as there.
file(GLOB luau_runner_vendored_sources CONFIGURE_DEPENDS
    "${luau_runner_luau}/Common/src/*.cpp"
    "${luau_runner_luau}/Ast/src/*.cpp"
    "${luau_runner_luau}/Bytecode/src/*.cpp"
    "${luau_runner_luau}/Compiler/src/*.cpp"
    "${luau_runner_luau}/VM/src/*.cpp")
if(NOT luau_runner_vendored_sources)
    message(FATAL_ERROR "External/luau in ${luau_runner_source_root} has no sources to compile")
endif()
add_library(bmx_luau_runner_luau STATIC ${luau_runner_vendored_sources})
target_include_directories(bmx_luau_runner_luau SYSTEM PUBLIC
    "${luau_runner_luau}/Common/include"
    "${luau_runner_luau}/Ast/include"
    "${luau_runner_luau}/Bytecode/include"
    "${luau_runner_luau}/Compiler/include"
    "${luau_runner_luau}/VM/include")
target_include_directories(bmx_luau_runner_luau PRIVATE
    "${luau_runner_luau}/VM/src" "${luau_runner_luau}/Bytecode/src")
target_compile_features(bmx_luau_runner_luau PRIVATE cxx_std_17)
if(MSVC)
    target_compile_definitions(bmx_luau_runner_luau PRIVATE _CRT_SECURE_NO_WARNINGS)
endif()

add_executable(bmx_luau_tests luau_tests.cpp)
target_compile_features(bmx_luau_tests PRIVATE cxx_std_20)
set_target_properties(bmx_luau_tests PROPERTIES CXX_EXTENSIONS OFF)
target_link_libraries(bmx_luau_tests PRIVATE bmx_luau_runner_luau)
if(MSVC)
    target_compile_options(bmx_luau_tests PRIVATE /W4 /WX /permissive- /EHsc)
else()
    target_compile_options(bmx_luau_tests PRIVATE -Wall -Wextra -Wpedantic -Werror)
    if(MINGW)
        # As in contrib/bmx-lab: runnable outside the compiler's PATH.
        target_link_options(bmx_luau_tests PRIVATE -static)
    endif()
endif()

enable_testing()

# ride_runtime_tests requires ride_runtime_qualified_fixture, which must never ship in the plugin.
# The runner makes it the way Extension/Plugins/Test/bmx_contact_runtime_host_fixture.inc does, in
# a build-dir copy of the plugin, before every test run that needs it, so the copy follows the
# source without a rebuild. It is C++ rather than a CMake script because CMake's file(READ) and
# file(WRITE) translate line endings on Windows, and the copy must differ from the source only in
# the gate.
add_test(NAME bmx_lua.stage_qualified_ride
    COMMAND bmx_luau_tests --stage-qualified-ride "${luau_runner_plugin}" "${luau_runner_qualified}")
set_tests_properties(bmx_lua.stage_qualified_ride PROPERTIES
    FIXTURES_SETUP bmx_lua_qualified_ride TIMEOUT 60 LABELS bmx_lua)

# One test per suite. The glob is re-checked on every build, so a suite another change adds is
# registered without editing this file; its text is read here to decide whether it needs the
# qualified copy, so a suite's file is also a configure dependency.
file(GLOB luau_runner_suites CONFIGURE_DEPENDS LIST_DIRECTORIES false
    "${luau_runner_plugin}/*_tests.lua" "${luau_runner_plugin}/tests.lua")
if(NOT luau_runner_suites)
    message(FATAL_ERROR "No BMX Lua suites were found in ${luau_runner_plugin}")
endif()
set_property(DIRECTORY APPEND PROPERTY CMAKE_CONFIGURE_DEPENDS ${luau_runner_suites})
set(luau_runner_staged_suites "")
foreach(suite IN LISTS luau_runner_suites)
    get_filename_component(module "${suite}" NAME_WLE)
    file(READ "${suite}" suite_text)
    # Requiring the fixture, or a suite that requires it, means running against the copy.
    string(REGEX MATCH "ride_runtime_qualified_fixture|contact_runtime_category_qualified_fixture|mounted_pose_qualified_fixture|\\./ride_runtime_tests|\\./ride_runtime_join_tests"
        needs_qualified "${suite_text}")
    if(needs_qualified)
        add_test(NAME bmx_lua.${module} COMMAND bmx_luau_tests "${luau_runner_qualified}" "${module}")
        set_tests_properties(bmx_lua.${module} PROPERTIES FIXTURES_REQUIRED bmx_lua_qualified_ride)
        list(APPEND luau_runner_staged_suites "${module}")
    else()
        add_test(NAME bmx_lua.${module} COMMAND bmx_luau_tests "${luau_runner_plugin}" "${module}")
    endif()
    set_tests_properties(bmx_lua.${module} PROPERTIES TIMEOUT 120 LABELS bmx_lua)
endforeach()
list(LENGTH luau_runner_suites luau_runner_suite_count)
message(STATUS "BMX Lua suites: ${luau_runner_suite_count}; against the qualified copy: ${luau_runner_staged_suites}")

# Composed suites. Each runs against a package of its own, which --stage-package copies before every
# run that needs it the way the Host test it replaces assembled its package: exactly the named
# modules, from the plugin, the frozen test data and suites/, and nothing else, so a module the
# package leaves out cannot be required. A module name given twice is refused. GENERATED modules are
# written once by ../oracle-freeze; until one exists its package's staging test fails and names it.
function(bmx_luau_package name)
    cmake_parse_arguments(PARSE_ARGV 1 package "" "" "MODULES;GENERATED;SUITES")
    if(package_UNPARSED_ARGUMENTS OR NOT package_SUITES OR NOT package_MODULES)
        message(FATAL_ERROR "bmx_luau_package(${name}) takes MODULES, optional GENERATED, and SUITES")
    endif()
    set(stems "")
    foreach(module IN LISTS package_MODULES package_GENERATED)
        get_filename_component(stem "${module}" NAME_WLE)
        list(APPEND stems "${stem}")
    endforeach()
    foreach(module IN LISTS package_MODULES)
        if(NOT EXISTS "${module}")
            message(FATAL_ERROR "BMX Lua package ${name} names ${module}, which does not exist")
        endif()
    endforeach()
    foreach(module IN LISTS package_GENERATED)
        if(NOT EXISTS "${module}")
            message(WARNING "BMX Lua package ${name} needs ${module}, which is not frozen yet. Its suites fail until "
                "contrib/bmx-lab/oracle-freeze writes it; contrib/bmx-lab/test-data/README.md has the command.")
        endif()
    endforeach()
    foreach(suite IN LISTS package_SUITES)
        if(NOT suite IN_LIST stems)
            message(FATAL_ERROR "BMX Lua package ${name} runs ${suite}, which is not one of its modules")
        endif()
    endforeach()
    string(MAKE_C_IDENTIFIER "${name}" fixture)
    set(copy "${luau_runner_packages}/${name}")
    add_test(NAME bmx_lua.stage_${fixture} COMMAND bmx_luau_tests --stage-package "${copy}" ${package_MODULES} ${package_GENERATED})
    set_tests_properties(bmx_lua.stage_${fixture} PROPERTIES FIXTURES_SETUP bmx_lua_package_${fixture} TIMEOUT 60 LABELS bmx_lua)
    foreach(suite IN LISTS package_SUITES)
        add_test(NAME bmx_lua.${suite} COMMAND bmx_luau_tests "${copy}" "${suite}")
        set_tests_properties(bmx_lua.${suite} PROPERTIES FIXTURES_REQUIRED bmx_lua_package_${fixture} TIMEOUT 120 LABELS bmx_lua)
    endforeach()
    set_property(GLOBAL APPEND PROPERTY bmx_luau_composed_suites ${package_SUITES})
    set_property(GLOBAL APPEND PROPERTY bmx_luau_packaged_modules ${package_MODULES} ${package_GENERATED})
endfunction()
# The plugin modules a package takes by name, as the Host test listed them.
function(bmx_luau_plugin_modules out)
    set(paths "")
    foreach(name IN LISTS ARGN)
        list(APPEND paths "${luau_runner_plugin}/${name}.lua")
    endforeach()
    set(${out} "${paths}" PARENT_SCOPE)
endfunction()

# The three native oracles, each with the modules its Host test packaged and the rows that test
# compared: equipment 8 cases / 1,269 assertions / 160 comparisons, force 25 / 2,618 / 83 and 18
# projections, spawn 2,048 comparisons (contrib/bmx-lab/test-data/README.md).
bmx_luau_plugin_modules(luau_runner_equipment_modules equipment equipment_tests)
bmx_luau_package(equipment-oracle
    MODULES ${luau_runner_equipment_modules} "${luau_runner_suite_dir}/equipment_oracle_tests.lua"
    GENERATED "${luau_runner_test_data}/equipment_reference_rows.lua"
    SUITES equipment_oracle_tests)
bmx_luau_plugin_modules(luau_runner_force_modules force_math tire brake pump force_solver forces force_tests)
bmx_luau_package(force-oracle
    MODULES ${luau_runner_force_modules} "${luau_runner_suite_dir}/force_oracle_tests.lua"
    GENERATED "${luau_runner_test_data}/force_reference_rows.lua"
    SUITES force_oracle_tests)
bmx_luau_plugin_modules(luau_runner_spawn_math_modules force_math bike_geometry bike_visual bike_spawn)
bmx_luau_package(spawn-math
    MODULES ${luau_runner_spawn_math_modules} "${luau_runner_suite_dir}/spawn_math_tests.lua"
    GENERATED "${luau_runner_test_data}/spawn_reference_rows.lua"
    SUITES spawn_math_tests)

# The Host-only cases, run against fake services that count every call (suites/fake_host.lua), and
# the equipment interruption trial's own suite. suites/runner_json.lua stands in for reskate.json.
bmx_luau_package(runner-json
    MODULES "${luau_runner_suite_dir}/runner_json.lua" "${luau_runner_suite_dir}/runner_json_tests.lua"
    SUITES runner_json_tests)
bmx_luau_plugin_modules(luau_runner_first_ride_modules lease_identity lease_source ride_input_mapping ride_input input catalog)
bmx_luau_package(first-ride-import
    MODULES ${luau_runner_first_ride_modules} "${luau_runner_suite_dir}/first_ride_import_tests.lua"
    SUITES first_ride_import_tests)
bmx_luau_plugin_modules(luau_runner_facade_modules bike_runtime)
bmx_luau_package(bike-facade
    MODULES ${luau_runner_facade_modules} "${luau_runner_suite_dir}/bike_facade_tests.lua"
    SUITES bike_facade_tests)
# The whole plugin, as the Host test packaged it, so a lazily required module cannot be missing. The
# eight scenarios share one VM where the Host made one for each (suites/menu_stock_switch_tests.lua).
file(GLOB luau_runner_plugin_modules CONFIGURE_DEPENDS LIST_DIRECTORIES false "${luau_runner_plugin}/*.lua")
bmx_luau_package(menu-stock-switch
    MODULES ${luau_runner_plugin_modules} "${luau_runner_suite_dir}/fake_host.lua" "${luau_runner_suite_dir}/runner_json.lua"
        "${luau_runner_suite_dir}/menu_stock_switch_tests.lua"
    SUITES menu_stock_switch_tests)
bmx_luau_plugin_modules(luau_runner_spawn_preflight_modules force_math bike_geometry bike_visual bike_spawn)
bmx_luau_package(spawn-preflight
    MODULES ${luau_runner_spawn_preflight_modules} "${luau_runner_suite_dir}/fake_host.lua" "${luau_runner_suite_dir}/runner_json.lua"
        "${luau_runner_suite_dir}/spawn_preflight_tests.lua"
    SUITES spawn_preflight_tests)
# The spawn scenarios that create, read, move and release fake_host's owned body, with the same
# plugin modules as the preflight.
bmx_luau_package(spawn-body
    MODULES ${luau_runner_spawn_preflight_modules} "${luau_runner_suite_dir}/fake_host.lua" "${luau_runner_suite_dir}/runner_json.lua"
        "${luau_runner_suite_dir}/spawn_body_tests.lua"
    SUITES spawn_body_tests)
# As the trial's README packages it: its fixture beside byte-identical copies of two plugin modules.
set(luau_runner_interruption "${luau_runner_lab}/equipment-interruption-trial/plugin")
bmx_luau_plugin_modules(luau_runner_interruption_modules equipment_runtime equipment_transition)
bmx_luau_package(equipment-interruption
    MODULES "${luau_runner_interruption}/fixture.lua" "${luau_runner_interruption}/fixture_tests.lua"
        ${luau_runner_interruption_modules} "${luau_runner_suite_dir}/runner_json.lua"
        "${luau_runner_suite_dir}/equipment_interruption_tests.lua"
    SUITES equipment_interruption_tests)
# The stationary rider observer's own suite needs only its sampler and bone list beside it.
set(luau_runner_observer "${luau_runner_lab}/stationary-anchor-observer/plugin")
bmx_luau_package(stationary-anchor-observer
    MODULES "${luau_runner_observer}/sampler.lua" "${luau_runner_observer}/bones.lua" "${luau_runner_observer}/sampler_tests.lua"
    SUITES sampler_tests)

# A lab folder's own suite (<lab>/<folder>/plugin/*_tests.lua, the plugin's own aside) reaches the
# runner only through a package. Configuring fails for one that no package stages, so it cannot go
# unrun the way fixture_tests.lua and sampler_tests.lua did before this.
file(GLOB luau_runner_lab_suites CONFIGURE_DEPENDS LIST_DIRECTORIES false "${luau_runner_lab}/*/plugin/*_tests.lua")
get_property(luau_runner_packaged GLOBAL PROPERTY bmx_luau_packaged_modules)
foreach(lab_suite IN LISTS luau_runner_lab_suites)
    get_filename_component(lab_suite_folder "${lab_suite}" DIRECTORY)
    if(NOT lab_suite_folder STREQUAL luau_runner_plugin AND NOT lab_suite IN_LIST luau_runner_packaged)
        message(FATAL_ERROR "${lab_suite} is a lab folder's own suite, but no bmx_luau_package stages it")
    endif()
endforeach()

# Counts, pinned so they outlive the plugin Host tests that checked them (separation step 6
# removes those tests). The driver prints its count line only after run() returned: "module=<suite>
# cases=<n> assertions=<n>", then every other number or boolean run() returned, sorted by name. A pin
# is a regular expression for that line after the module name, and it must reach the line's end
# ([^ -~] is the line break). CTest ignores the exit code of a test with PASS_REGULAR_EXPRESSION, so a
# "bmx_luau_tests failed" line fails it as well.
function(bmx_luau_pin suite fields)
    if(NOT TEST bmx_lua.${suite})
        message(FATAL_ERROR "bmx_lua.${suite} has a count pin but is not registered: a pinned suite was renamed or removed")
    endif()
    set_tests_properties(bmx_lua.${suite} PROPERTIES
        PASS_REGULAR_EXPRESSION "bmx_luau_tests: module=${suite} ${fields}[^ -~]"
        FAIL_REGULAR_EXPRESSION "bmx_luau_tests failed")
endfunction()
# The oracle suites and the interruption suite replace a Host test with a composed one, so they pin
# what the Host run recorded in its receipt of 2026-10-25 06:59Z (../test-data/README.md). The Host
# test asserted 8 cases, more than 1,000 assertions and 160 comparisons; 25, more than 1,800, 83 and 18
# projections; 2,048 comparisons; 13 cases and at least 50 assertions.
bmx_luau_pin(equipment_oracle_tests "cases=8 assertions=1269 comparisons=160 native_actions=0")
bmx_luau_pin(force_oracle_tests "cases=25 assertions=2618 comparisons=83 native_actions=0 projections=18")
bmx_luau_pin(spawn_math_tests "cases=9 assertions=2340 comparisons=2048 native_actions=0")
bmx_luau_pin(equipment_interruption_tests "cases=13 assertions=1542 native_actions=0")
# The two spawn suites replace the twenty scenarios of the spawn Host test that do not run the spawn
# trial's own entry.
# The Host counted only that test's 2,048 comparisons (spawn_math_tests above) and asserted the rest
# one by one, so these pin the counts the suites made when they were ported: one case per Host
# scenario, and every Host assertion and per-tick bound counted.
bmx_luau_pin(spawn_preflight_tests "cases=12 assertions=2769 native_actions=0")
bmx_luau_pin(spawn_body_tests "cases=8 assertions=354 native_actions=0")
# The plugin suites the Host ran pin what its tests asserted (Extension/Plugins/Test/plugin_tests.cpp
# and bmx_contact_runtime_host_fixture.inc at cb1c246): exact counts where they were exact, and the
# bounds where they were bounds.
bmx_luau_pin(tests "cases=12 assertions=1216 native_actions=0")
bmx_luau_pin(equipment_runtime_tests "cases=13 assertions=260 native_actions=0")
bmx_luau_pin(bike_runtime_core_persist_tests "cases=17 assertions=185 native_actions=0")
bmx_luau_pin(runtime_progress_fault_tests "cases=1 assertions=12 native_actions=0")
bmx_luau_pin(ride_runtime_tests "cases=48 assertions=128")
# At least 10 cases and 100 assertions.
bmx_luau_pin(equipment_transition_tests "cases=[1-9][0-9]+ assertions=[1-9][0-9][0-9]+ native_actions=0")
# At least 8 cases and 100 assertions.
bmx_luau_pin(recovery_tests "cases=([89]|[1-9][0-9]+) assertions=[1-9][0-9][0-9]+ native_actions=0")
# 16 cases and more than 300 assertions.
bmx_luau_pin(trick_tests "cases=16 assertions=(30[1-9]|3[1-9][0-9]|[4-9][0-9][0-9]|[1-9][0-9][0-9][0-9]+) native_actions=0")

# A composed suite that no package runs would pass by never running.
file(GLOB luau_runner_composed_files CONFIGURE_DEPENDS LIST_DIRECTORIES false "${luau_runner_suite_dir}/*_tests.lua")
get_property(luau_runner_composed GLOBAL PROPERTY bmx_luau_composed_suites)
foreach(suite_file IN LISTS luau_runner_composed_files)
    get_filename_component(suite "${suite_file}" NAME_WLE)
    if(NOT suite IN_LIST luau_runner_composed)
        message(FATAL_ERROR "${suite_file} is a composed suite, but no bmx_luau_package runs it")
    endif()
endforeach()
message(STATUS "BMX Lua composed suites: ${luau_runner_composed}")

# The runner's own boundary: require is ./name in one folder, globals are read only, there is no
# reskate API, and a bad name or a module without run() is refused with its reason.
add_test(NAME bmx_lua_runner.self_test COMMAND bmx_luau_tests --self-test "${luau_runner_plugin}")
add_test(NAME bmx_lua_runner.refuses_path_name COMMAND bmx_luau_tests "${luau_runner_plugin}" "../plugin/forces")
set_tests_properties(bmx_lua_runner.refuses_path_name PROPERTIES
    PASS_REGULAR_EXPRESSION "bmx_luau_tests failed: a suite name is 1 to 128 letters")
add_test(NAME bmx_lua_runner.refuses_module_without_run COMMAND bmx_luau_tests "${luau_runner_plugin}" force_math)
set_tests_properties(bmx_lua_runner.refuses_module_without_run PROPERTIES
    PASS_REGULAR_EXPRESSION "bmx_luau_tests failed: .*force_math has no run\\(\\) function")
add_test(NAME bmx_lua_runner.refuses_missing_suite COMMAND bmx_luau_tests "${luau_runner_plugin}" no_such_suite_tests)
set_tests_properties(bmx_lua_runner.refuses_missing_suite PROPERTIES
    PASS_REGULAR_EXPRESSION "bmx_luau_tests failed: .*there is no no_such_suite_tests\\.lua")
set_tests_properties(bmx_lua_runner.self_test bmx_lua_runner.refuses_path_name
    bmx_lua_runner.refuses_module_without_run bmx_lua_runner.refuses_missing_suite PROPERTIES TIMEOUT 60 LABELS bmx_lua_runner)

# Staging's refusals and manifest. Each case fills a scratch folder of its own, which it must find
# absent, with a two-module stand-in plugin and its destinations, so the real plugin is neither read
# nor written and a case never removes a file it did not make. The setup test clears the case
# folders first. They are siblings, not one parent, so cases running in parallel never race to make
# a shared folder.
set(luau_runner_stage_scratch "${CMAKE_CURRENT_BINARY_DIR}/stage-regression")
add_test(NAME bmx_lua_runner.stage_regression_reset COMMAND "${CMAKE_COMMAND}" -E rm -rf
    "${luau_runner_stage_scratch}-unrelated-destination" "${luau_runner_stage_scratch}-planted-fixture"
    "${luau_runner_stage_scratch}-exact-manifest" "${luau_runner_stage_scratch}-category-manifest"
    "${luau_runner_stage_scratch}-package-sources")
set_tests_properties(bmx_lua_runner.stage_regression_reset PROPERTIES FIXTURES_SETUP bmx_lua_stage_regression)
# Unrelated .lua files alone, beside a fixture-named file (the old heuristic deleted them there) and
# inside a real earlier copy: each refused, with every byte left as it was.
add_test(NAME bmx_lua_runner.stage_refuses_unrelated_destination COMMAND bmx_luau_tests --stage-regression
    unrelated-destination "${luau_runner_stage_scratch}-unrelated-destination")
# The fixture planted in the source plugin: refused before any copy folder exists.
add_test(NAME bmx_lua_runner.stage_refuses_planted_fixture COMMAND bmx_luau_tests --stage-regression
    planted-fixture "${luau_runner_stage_scratch}-planted-fixture")
# A fresh stage, a rerun and a dropped module: exactly the modules, the fixture and their manifest.
add_test(NAME bmx_lua_runner.stage_writes_exact_manifest COMMAND bmx_luau_tests --stage-regression
    exact-manifest "${luau_runner_stage_scratch}-exact-manifest")
add_test(NAME bmx_lua_runner.stage_writes_category_manifest COMMAND bmx_luau_tests --stage-regression
    category-manifest "${luau_runner_stage_scratch}-category-manifest")
# A package: two modules with one name, a non-module, a missing module, a generated Ride fixture and a
# copy inside a module's folder refused; exactly the named modules and their manifest, twice over.
add_test(NAME bmx_lua_runner.stage_package_takes_exactly_its_modules COMMAND bmx_luau_tests --stage-regression
    package-sources "${luau_runner_stage_scratch}-package-sources")
set_tests_properties(bmx_lua_runner.stage_refuses_unrelated_destination bmx_lua_runner.stage_refuses_planted_fixture
    bmx_lua_runner.stage_writes_exact_manifest bmx_lua_runner.stage_writes_category_manifest
    bmx_lua_runner.stage_package_takes_exactly_its_modules PROPERTIES FIXTURES_REQUIRED bmx_lua_stage_regression)
set_tests_properties(bmx_lua_runner.stage_regression_reset bmx_lua_runner.stage_refuses_unrelated_destination
    bmx_lua_runner.stage_refuses_planted_fixture bmx_lua_runner.stage_writes_exact_manifest bmx_lua_runner.stage_writes_category_manifest
    bmx_lua_runner.stage_package_takes_exactly_its_modules PROPERTIES TIMEOUT 60 LABELS bmx_lua_runner)
