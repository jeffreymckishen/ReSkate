cmake_minimum_required(VERSION 3.24)
project(BmxFpvCheck LANGUAGES CXX)
get_filename_component(stock "../.." ABSOLUTE)
add_executable(bmx_fpv_check main.cpp)
set_property(TARGET bmx_fpv_check PROPERTY MSVC_RUNTIME_LIBRARY MultiThreaded)
target_compile_features(bmx_fpv_check PRIVATE cxx_std_20)
target_compile_options(bmx_fpv_check PRIVATE /W4 /WX /permissive- /utf-8 /EHsc)
target_compile_definitions(bmx_fpv_check PRIVATE WIN32_LEAN_AND_MEAN NOMINMAX UNICODE _UNICODE)
target_include_directories(bmx_fpv_check PRIVATE "${stock}/sdk" "${stock}/out/generated")
target_link_directories(bmx_fpv_check PRIVATE "${stock}/out/Release")
target_link_libraries(bmx_fpv_check PRIVATE
    dingosdk_mods dingosdk_mod_list dingosdk_logging dingosdk_content_cache
    dingosdk_game_archives dingosdk_native_db dingosdk_frostbite dingosdk_miniz
    dingosdk_lz4 dingosdk_zstd dingosdk_console_core dingosdk_json dingosdk_launcher_support
    dingosdk_custom_level_manifest dingosdk_supported_build dingosdk_crash_report_client
    bcrypt shell32 winhttp dbghelp crypt32)
