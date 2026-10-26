cmake_minimum_required(VERSION 3.24)
project(ReSkateBmxOracleFreeze LANGUAGES CXX)

# One console program, built and run once by hand, that freezes the native BMX reference rows into Lua
# data modules for the Luau runner (README.md). It compiles against a ReSkate checkout that still has
# the native BMX headers. Neither the root build nor the lab harness builds it, and the shipped plugin
# never reads what it writes. The static runtime keeps it runnable without a Visual Studio environment.
set(CMAKE_MSVC_RUNTIME_LIBRARY "MultiThreaded$<$<CONFIG:Debug>:Debug>")
get_filename_component(oracle_default_source "${CMAKE_CURRENT_SOURCE_DIR}/../../.." ABSOLUTE)
set(RESKATE_SOURCE_DIR "${oracle_default_source}" CACHE PATH
    "ReSkate checkout whose native BMX headers the reference rows are frozen from")
get_filename_component(oracle_source "${RESKATE_SOURCE_DIR}" ABSOLUTE BASE_DIR "${CMAKE_CURRENT_SOURCE_DIR}")
# The five headers the Host tests compiled, the JSON value model the Host used, its RapidJSON and its
# manifest, and the Host test itself, whose replayed lines the program finds and hashes.
foreach(required Engine/Game/BMX/bmx_chassis_control.h Engine/Game/BMX/bmx_interaction.h
        Engine/Game/BMX/equipment_switch.h Extension/BMX/bmx_world_transform.h Extension/BMX/bmx_collision_envelope.h
        Engine/Core/Json/json.cpp External/rapidjson/reader.h External/manifest.json Extension/Plugins/Test/plugin_tests.cpp)
    if(NOT EXISTS "${oracle_source}/${required}")
        message(FATAL_ERROR "RESKATE_SOURCE_DIR (${oracle_source}) has no ${required}. The rows can only be frozen "
            "from a ReSkate checkout that still has the native BMX code, such as the tag bmx-native-final.")
    endif()
endforeach()
# This program's own files are recorded relative to the checkout that holds this folder, three levels
# up, so the path in the committed rows names no one's disk, whichever checkout the rows come from.
get_filename_component(oracle_generator_root "${CMAKE_CURRENT_SOURCE_DIR}/../../.." ABSOLUTE)
file(RELATIVE_PATH oracle_generator_folder "${oracle_generator_root}" "${CMAKE_CURRENT_SOURCE_DIR}")
# The static UCRT that gives the rows their sin, cos and atan2 comes from this Windows SDK.
set(oracle_windows_sdk "")
if(CMAKE_VS_WINDOWS_TARGET_PLATFORM_VERSION)
    set(oracle_windows_sdk "${CMAKE_VS_WINDOWS_TARGET_PLATFORM_VERSION}")
endif()

add_executable(bmx_oracle_freeze oracle_freeze.cpp "${oracle_source}/Engine/Core/Json/json.cpp")
target_compile_features(bmx_oracle_freeze PRIVATE cxx_std_20)
set_target_properties(bmx_oracle_freeze PROPERTIES CXX_EXTENSIONS OFF)
target_include_directories(bmx_oracle_freeze PRIVATE "${oracle_source}")
# RapidJSON as cmake/Core.cmake gives it to dingosdk_json: a system include, so its warnings stay its own.
target_include_directories(bmx_oracle_freeze SYSTEM PRIVATE "${oracle_source}/External")
target_compile_definitions(bmx_oracle_freeze PRIVATE
    "BMX_ORACLE_RESKATE_SOURCE_DIR=\"${oracle_source}\""
    "BMX_ORACLE_GENERATOR_ROOT=\"${oracle_generator_root}\""
    "BMX_ORACLE_GENERATOR_FOLDER=\"${oracle_generator_folder}\""
    "BMX_ORACLE_CONFIGURATION=\"$<CONFIG>\""
    "BMX_ORACLE_WINDOWS_SDK=\"${oracle_windows_sdk}\"")
if(MSVC)
    target_compile_options(bmx_oracle_freeze PRIVATE /W4 /WX /permissive- /EHsc)
else()
    target_compile_options(bmx_oracle_freeze PRIVATE -Wall -Wextra -Wpedantic -Werror)
    # json.cpp keeps the level the root build gives it off Windows, where it is not built with -Werror.
    set_source_files_properties("${oracle_source}/Engine/Core/Json/json.cpp" PROPERTIES COMPILE_OPTIONS "-Wno-error")
endif()
