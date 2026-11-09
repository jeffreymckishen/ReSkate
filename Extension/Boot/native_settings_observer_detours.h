#pragma once

#if defined(DINGOSDK_DEV_TOOLS)
#include "Engine/Game/Profile/local_settings_observer_policy.h"
#include <Windows.h>
#include <atomic>
#include <cstdint>
#include <optional>

namespace dingosdk::native_settings_observer_detail {
using Gate = bool (__fastcall*)(std::uintptr_t);
using Configure = std::uint32_t (__fastcall*)(std::uintptr_t, std::uintptr_t);
enum class Caller : std::uint8_t { unknown, first, second };
struct GateObservation {
    Caller caller{Caller::unknown};
    bool context_current{}, query_coherent{}, primary_query_match{}, typed_query_coherent{};
    bool user_coherent{}, user_present{}, primary_index_zero{}, guest{}, user_provider{}, global_provider{};
    bool guest_eligible{}, witnesses_agree{}, query_storage_present{};
};
struct StorageObservation {
    bool context_current{}, path_coherent{}, path_stable{};
    const char* path_verdict{"unobserved"};
};
struct Context {
    // Hook preparation publishes permanent original relays before enable. They
    // remain callable after detach and are never cleared during rollback.
    std::atomic<Gate> original_gate{};
    std::atomic<Configure> original_configure{};
    std::optional<GateObservation> (*inspect_gate)(std::uintptr_t, std::uintptr_t){};
    std::optional<StorageObservation> (*inspect_storage)(std::uintptr_t, std::uintptr_t){};
    void (*note_gate)(const GateObservation&, bool, std::uint32_t, std::uint32_t){};
    void (*note_storage)(const StorageObservation&, std::uint32_t, std::uint32_t, std::uint32_t){};
};

// This is the actual composition used by the ABI detours. Constructed tests
// inject original functions and observation callbacks without installing hooks.
inline bool gate(Context& context, std::uintptr_t query, std::uintptr_t caller, std::uint32_t entry_error) {
    std::optional<GateObservation> observation;
    const auto original = context.original_gate.load(std::memory_order_acquire);
    return local_settings_observer_policy::observe_native(entry_error,
        [&] { if (context.inspect_gate) observation = context.inspect_gate(query, caller); },
        [&] { return original(query); },
        [&](bool result, std::uint32_t native_error) {
            if (observation && context.note_gate) context.note_gate(*observation, result, entry_error, native_error);
        }, []() noexcept { return static_cast<std::uint32_t>(GetLastError()); },
        [](std::uint32_t error) noexcept { SetLastError(error); });
}
inline std::uint32_t configure(Context& context, std::uintptr_t platform, std::uintptr_t configuration,
    std::uint32_t entry_error) {
    std::optional<StorageObservation> observation;
    const auto original = context.original_configure.load(std::memory_order_acquire);
    return local_settings_observer_policy::observe_native(entry_error,
        [&] { if (context.inspect_storage) observation = context.inspect_storage(platform, configuration); },
        [&] { return original(platform, configuration); },
        [&](std::uint32_t result, std::uint32_t native_error) {
            if (observation && context.note_storage) context.note_storage(*observation, result, entry_error, native_error);
        }, []() noexcept { return static_cast<std::uint32_t>(GetLastError()); },
        [](std::uint32_t error) noexcept { SetLastError(error); });
}
}
#endif
