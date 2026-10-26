#pragma once
#include "local_native_settings.h"
#include <array>
#include <cstddef>
#include <cstdint>

// The game's local settings storage as an isolated offline development launch meets it
// (Extension/Profile/offline_dev_profile.cpp). Offline and Steam launches with an isolated data root
// both reached the same settings gate: the group-zero query was incomplete, its storage absent, its
// load state idle (5) with no deferred load. The real index-zero native user had its Guest flag
// set, no provider of its own and no global EA/Origin provider, so the gate answered false and the
// first settings query never loaded. The PC storage itself accepts that Guest and keeps its files
// under the user's own name.
namespace dingosdk::game::build::v20260929::offline_dev_profile {
// bool gate(query): whether a settings query may use local storage. Its two inspected callers
// leave the real query in RCX.
inline constexpr std::uintptr_t storage_gate = 0x5c6700;
inline constexpr std::array<unsigned char, 20> storage_gate_prefix{
    0x48,0x89,0x5c,0x24,0x18,0x56,0x48,0x83,0xec,0x20,
    0x48,0x89,0x7c,0x24,0x30,0xe8,0xac,0x5d,0x2e,0x01};
// The two callers whose false answer may be adapted, each a CALL storage_gate: the ordinary query
// update, and the query's actual list/read request. The gate sees their return addresses.
inline constexpr std::uintptr_t query_update_call = 0x5d2450;
inline constexpr std::array<unsigned char, 5> query_update_call_prefix{0xe8,0xab,0x42,0xff,0xff};
inline constexpr std::uintptr_t query_update_return = 0x5d2455;
inline constexpr std::uintptr_t list_read_call = 0x5cc638;
inline constexpr std::array<unsigned char, 5> list_read_call_prefix{0xe8,0xc3,0xa0,0xff,0xff};
inline constexpr std::uintptr_t list_read_return = 0x5cc63d;

// uint32 configure(platform, configuration): configures PC storage before its first file
// operation. 11 is its own invalid-path result. A refused configuration makes the native storage
// initializer clean up its interface, and its caller then read that null interface (at 41ac0a4,
// when an early guard misread the path as UTF-16), so a refused path can stop the game.
inline constexpr std::uintptr_t configure_storage = 0x5493080;
inline constexpr std::array<unsigned char, 19> configure_storage_prefix{
    0x40,0x53,0x48,0x81,0xec,0x40,0x01,0x00,0x00,0x48,
    0x8b,0x05,0x30,0x13,0xd3,0x01,0x48,0x33,0xc4};
inline constexpr std::uint32_t configure_invalid_path = 11;
// The platform's vtable when it is PC storage, and the configuration's path: a char* of UTF-8 (not
// UTF-16) holding at most 260 bytes before its NUL.
inline constexpr std::uintptr_t pc_storage_vtable = 0x68254b8;
inline constexpr std::uintptr_t configuration_path = 0x90;
inline constexpr std::size_t maximum_path_bytes = 260;

// The profile settings manager holds, at +0x40/+0x48, a vector of at most three asynchronous
// settings queries, group zero (LocalPerDevice) first. Native 8544b0 -> 5c67f0(manager, 0) reads
// the first one and calls its vtable + 8.
inline constexpr std::uintptr_t settings_manager = local_native_settings::profile_settings_manager;
inline constexpr std::uintptr_t manager_queries_begin = 0x40, manager_queries_end = 0x48;
inline constexpr std::size_t maximum_queries = 3;
inline constexpr std::uintptr_t query_method_slot = 8;
// The one query type with a proven completion byte: its vtable + 8 method reads +0x70
// (movzx eax, byte [rcx+70]; ret). Defaults that succeeded and handled errors both complete it.
inline constexpr std::uintptr_t settings_query_vtable = 0x608fc38;
inline constexpr std::uintptr_t settings_query_completed = 0x204a50;
inline constexpr std::array<unsigned char, 5> settings_query_completed_prefix{0x0f,0xb6,0x41,0x70,0xc3};
// That query's fields: its storage, the completion byte, the list and read requests, the load
// state and its deferred flag, the save state and its deferred flag.
inline constexpr std::size_t settings_query_size = 0x90;
inline constexpr std::uintptr_t query_storage = 0x60, query_completed = 0x70, query_list_request = 0x74,
    query_read_request = 0x78, query_load_state = 0x80, query_deferred_load = 0x84, query_save_state = 0x88,
    query_deferred_save = 0x8c;

// The native users. user_manager points to a manager whose tree (an anchor at +8 whose root is at
// +0x18) maps keys to services; the user service's key is at +0x38. Tree nodes are 0x30 bytes:
// right child at +0, left child at +8, key at +0x20, service at +0x28.
inline constexpr std::uintptr_t user_manager = 0x73c7a98;
inline constexpr std::uintptr_t manager_tree_anchor = 8, manager_tree_root = 0x18, manager_service_key = 0x38;
inline constexpr std::size_t tree_node_size = 0x30;
inline constexpr std::uintptr_t node_right = 0, node_left = 8, node_key = 0x20, node_service = 0x28;
// The user service's type, and its users: a vector of 0x28-byte records at +0x240/+0x248, each
// with its user at +8, the user's native index at +0x1c and a removed flag at +0x20. Native 18ac790
// selects the first record with index 0, not removed and with a user.
inline constexpr std::uintptr_t user_service_vtable = 0x60e9950, user_service_method = 0x18ac8a0;
inline constexpr std::uintptr_t user_service_method_slot = 0x28;
inline constexpr std::uintptr_t service_records_begin = 0x240, service_records_end = 0x248;
inline constexpr std::size_t user_record_size = 0x28;
inline constexpr std::uintptr_t record_user = 8, record_index = 0x1c, record_removed = 0x20;
// A native user's type, and its Guest flag at +0x1b8, read by its vtable + 0x30 method
// (movzx eax, byte [rcx+1b8]; ret). The primary constructor 272b6a0 also sets that flag when no
// native provider is built. The user's native index is at +0x140 and its own provider at +0x148.
inline constexpr std::uintptr_t user_vtable = 0x634f110, user_guest_method = 0x272c9b0;
inline constexpr std::uintptr_t user_guest_method_slot = 0x30;
inline constexpr std::array<unsigned char, 8> user_guest_method_prefix{0x0f,0xb6,0x81,0xb8,0x01,0x00,0x00,0xc3};
inline constexpr std::uintptr_t user_index = 0x140, user_provider = 0x148, user_guest = 0x1b8;
// The global EA/Origin account provider, absent offline.
inline constexpr std::uintptr_t global_provider = 0x74cbc50;
}
