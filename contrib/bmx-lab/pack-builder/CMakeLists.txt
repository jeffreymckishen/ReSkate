cmake_minimum_required(VERSION 3.24)
project(ReSkateBmxPackBuilder LANGUAGES C CXX)

# One console program, run by hand, that builds the private articulated bike model pack from the FPV
# template (README.md; ../Build-BmxNativeAssets.ps1 and ../Build-BmxFreeModel.ps1 call it). ReSkate's
# root build no longer builds it. It compiles ReSkate's general game-archive and Frostbite resource
# readers from a ReSkate checkout and needs no BMX code there. It uses Windows and BCrypt, as those
# readers do. The static runtime keeps it runnable without a Visual Studio environment on PATH.
if(NOT WIN32)
    message(FATAL_ERROR "The bike pack builder runs on Windows only.")
endif()
set(CMAKE_CXX_STANDARD 20)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_CXX_EXTENSIONS OFF)
set(CMAKE_MSVC_RUNTIME_LIBRARY "MultiThreaded$<$<CONFIG:Debug>:Debug>")

# The ReSkate checkout, as a cache path like the Luau runner's, so the builder builds from any checkout
# and from the mod's own repository. It defaults to the checkout that holds this folder. Pass an
# absolute path.
get_filename_component(pack_builder_default_source "${CMAKE_CURRENT_SOURCE_DIR}/../../.." ABSOLUTE)
set(RESKATE_SOURCE_DIR "${pack_builder_default_source}" CACHE PATH
    "ReSkate checkout whose game-archive and resource readers the bike pack builder compiles")
get_filename_component(pack_builder_source "${RESKATE_SOURCE_DIR}" ABSOLUTE BASE_DIR "${CMAKE_CURRENT_SOURCE_DIR}")

# The same files as cmake/Core.cmake's dingosdk_frostbite, dingosdk_native_db and dingosdk_game_archives,
# and cmake/Dependencies.cmake's LZ4, Zstandard and miniz, which those link.
set(pack_builder_readers
    Engine/Resource/binary_io.cpp
    Engine/Resource/binary_bundle.cpp
    Engine/Resource/cas_codec.cpp
    Engine/Resource/ebx_document.cpp
    Engine/Resource/ebx_fixup_repair.cpp
    Engine/Resource/ebx_merge.cpp
    Engine/Resource/material_grid.cpp
    Engine/Resource/shader_lookup.cpp
    Engine/Resource/bundle_ref_table.cpp
    Engine/Resource/ebx_writer.cpp
    Engine/Resource/toc.cpp
    Engine/Resource/texture.cpp
    Engine/Resource/mesh_set.cpp
    Engine/Resource/skeleton_asset.cpp
    Engine/Vfs/native_db.cpp
    Engine/Vfs/game_archives.cpp
    Engine/Vfs/game_bundles.cpp
    Engine/Vfs/item_thumbnails.cpp
    Engine/Vfs/game_textures.cpp)
foreach(required IN LISTS pack_builder_readers ITEMS External/lz4/lz4.c External/miniz/miniz.c
        External/zstd/lib/zstd.h External/bcdec/bcdec.h)
    if(NOT EXISTS "${pack_builder_source}/${required}")
        message(FATAL_ERROR "RESKATE_SOURCE_DIR (${pack_builder_source}) has no ${required}. "
            "Pass -DRESKATE_SOURCE_DIR=<a ReSkate checkout>.")
    endif()
endforeach()
list(TRANSFORM pack_builder_readers PREPEND "${pack_builder_source}/")
message(STATUS "BMX bike pack builder: readers from ${pack_builder_source}")

# The third-party libraries keep their own warning level and definitions, as in the root build.
add_library(bmx_pack_builder_lz4 STATIC "${pack_builder_source}/External/lz4/lz4.c")
target_include_directories(bmx_pack_builder_lz4 SYSTEM PUBLIC "${pack_builder_source}/External/lz4")
file(GLOB pack_builder_zstd_sources CONFIGURE_DEPENDS
    "${pack_builder_source}/External/zstd/lib/common/*.c"
    "${pack_builder_source}/External/zstd/lib/compress/*.c"
    "${pack_builder_source}/External/zstd/lib/decompress/*.c")
add_library(bmx_pack_builder_zstd STATIC ${pack_builder_zstd_sources})
target_include_directories(bmx_pack_builder_zstd SYSTEM PUBLIC "${pack_builder_source}/External/zstd/lib")
target_compile_definitions(bmx_pack_builder_zstd PRIVATE ZSTD_LEGACY_SUPPORT=0 ZSTD_DISABLE_ASM)
add_library(bmx_pack_builder_miniz STATIC "${pack_builder_source}/External/miniz/miniz.c")
target_include_directories(bmx_pack_builder_miniz SYSTEM PUBLIC "${pack_builder_source}/External/miniz")
target_compile_definitions(bmx_pack_builder_miniz PUBLIC
    MINIZ_NO_ARCHIVE_WRITING_APIS MINIZ_NO_ZLIB_APIS MINIZ_NO_STDIO MINIZ_NO_TIME)

# ReSkate's own code and the builder get the options ReSkate's root build gives its targets
# (dingosdk_configure_target in cmake/ProjectOptions.cmake): with MSVC, /W4 /WX.
function(pack_builder_target target)
    target_include_directories(${target} PRIVATE "${pack_builder_source}")
    target_compile_definitions(${target} PRIVATE WIN32_LEAN_AND_MEAN NOMINMAX UNICODE _UNICODE)
    if(MSVC)
        target_compile_options(${target} PRIVATE /W4 /WX /MP /permissive- /EHsc)
    else()
        target_compile_options(${target} PRIVATE -Wall -Wextra -Wno-missing-field-initializers -Wno-unused-function
            -Wno-array-bounds)
    endif()
endfunction()

add_library(bmx_pack_builder_readers STATIC ${pack_builder_readers})
pack_builder_target(bmx_pack_builder_readers)
target_include_directories(bmx_pack_builder_readers SYSTEM PRIVATE "${pack_builder_source}/External/bcdec")
target_link_libraries(bmx_pack_builder_readers PRIVATE bmx_pack_builder_lz4 bmx_pack_builder_zstd bmx_pack_builder_miniz)

add_executable(bmx_native_pack_builder build_native_bike_pack.cpp)
pack_builder_target(bmx_native_pack_builder)
target_link_libraries(bmx_native_pack_builder PRIVATE bmx_pack_builder_readers bcrypt)
