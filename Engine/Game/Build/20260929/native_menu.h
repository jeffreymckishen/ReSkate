#pragma once
#include "Engine/Game/Build/fingerprint.h"
#include <cstdint>

namespace dingosdk::game::build::v20260929::native_menu {
// Native void-action descriptor copied for menu actions, and the invoker it
// holds at +0x40.
inline constexpr std::uintptr_t action_prototype = 0x7f72df0;
inline constexpr std::uintptr_t action_invoker = 0x9769a0;

// The data model's record loader: Handle (manager, record, bool). It assumes DataModelObject at
// +18/+20 (Extension/UI/NativeMenu/native_menu_data.h; hook target).
inline constexpr Fingerprint model_record_load_contract{0x1918520,
    {0x48,0x89,0x5c,0x24,0x08,0x55,0x56,0x57,0x41,0x54,0x41,0x55,0x41,0x56,0x41,0x57,
     0x48,0x83,0xec,0x50,0x41,0xbd,0x00,0x01,0x00,0x00,0x48,0x8d,0x6a,0xf0,0x66,0x44}};

// Type information
// Native widget blueprint asset.
inline constexpr std::uintptr_t widget_blueprint_type = 0x77658b8;
// Exported asset record (styles and other list entries).
inline constexpr std::uintptr_t asset_record_type = 0x7492f00;
// Asset list holding exported records.
inline constexpr std::uintptr_t asset_list_type = 0x7492f90;

// Read-only UI asset inspection uses the same reflected layouts as
// native_menu_data. Keep their build-specific fields here as well.
inline constexpr std::uint32_t type_metadata = 0;
// ClassInfo's superclass TypeInfo (0x3dc4960), also mapped in named_settings.h.
inline constexpr std::uint32_t type_super = 0x20;
inline constexpr std::uint32_t metadata_fields_count = 0x2a;
inline constexpr std::uint32_t metadata_asset_fields = 0x38, metadata_structure_fields = 0x60;
inline constexpr std::uint32_t metadata_array_element = 0x30;
inline constexpr std::uint32_t reflected_field_stride = 24, reflected_field_hash = 0;
inline constexpr std::uint32_t reflected_field_offset = 8, reflected_field_type = 16;
inline constexpr std::uint32_t asset_domain = 0x16, domain_parent = 0x42;
inline constexpr std::uint16_t asset_domain_limit = 0xbbf;
inline constexpr std::uint32_t record_data_type = 0x18, record_data = 0x20, record_name = 0x28;
inline constexpr std::uint32_t array_count_before = 4;
inline constexpr std::uint32_t model_registry_begin = 0x98, model_registry_end = 0xa0;
inline constexpr std::uint32_t model_record_stride = 40, model_record_value = 8;
inline constexpr std::uint32_t model_record_root = 16, model_record_type_index = 24, model_record_parent = 28;
inline constexpr std::uint32_t type_registry_begin = 0x600, type_registry_end = 0x608;
inline constexpr std::uint32_t type_registry_stride = 72, type_registry_values = 8;

// UI textures (also used by the native compass indicator).
// Pointer to the RimeTextureAsset registry; its table and critical-section
// layout are verified by 0x4313bc0 / 0x4313cb0.
inline constexpr std::uintptr_t texture_registry = 0x775dfe8;
inline constexpr std::uintptr_t image_asset_vtable = 0x65ade20;
inline constexpr std::uintptr_t image_asset_type = 0x7767800;
inline constexpr std::uintptr_t texture_asset_vtable = 0x65aed88;
inline constexpr std::uintptr_t texture_asset_type = 0x7768538;

// Notes
// named_asset mirrors the native asset-domain parent traversal at 0x41b5780.
// Shutdown and multiplayer pause dumps fault at 0x3dc5eaa while destroying a
// menu item whose widget asset was unloaded.
}
