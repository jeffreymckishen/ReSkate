#include "offline_dev_profile.h"
#include "offline_dev_profile_guard.h"
#include "offline_dev_profile_path.h"
#include "Engine/Core/Hooks/hooks.h"
#include "Engine/Core/Log/logging.h"
#include "Engine/Core/Platform/launcher_support.h"
#include "Engine/Core/Platform/memory.h"
#include "Engine/Core/Platform/user_data_paths.h"
#include "Engine/Game/Build/addresses.h"
#include "Engine/Game/Build/image_identity.h"
#include "Engine/Game/Build/20260929/offline_dev_profile.h"
#include <Windows.h>
#include <intrin.h>
#include <array>
#include <atomic>
#include <mutex>
#include <sstream>

namespace dingosdk {
namespace {
namespace layout = addr::offline_dev_profile;
namespace guard = offline_dev_profile_guard;
namespace paths = offline_dev_profile_path;
// The game's settings gate is bool(query). The two inspected callers both
// leave their real settings query in RCX. Preserve that register through the
// trampoline and use it only to restrict the offline adaptation to group zero.
using Gate = bool (__fastcall*)(std::uintptr_t);
using Configure = std::uint32_t (__fastcall*)(std::uintptr_t, std::uintptr_t);
// What the gate sees as its return address from the two callers whose false answer may change.
constexpr std::array<std::uintptr_t, 2> adapted_returns{layout::query_update_return, layout::list_read_return};
struct State {
    std::atomic<Gate> original{};
    std::atomic<Configure> configure{};
    std::atomic<std::uintptr_t> base{};
    std::atomic<bool> ready{};
    std::atomic<const char*> status{"not_requested"};
    std::atomic<const char*> user_status{"unobserved"};
    std::atomic<const char*> path_status{"unobserved"};
    std::atomic<std::uint64_t> invocations{}, native_allowed{}, adapted{}, rejected{};
    std::atomic<std::uint64_t> paths_allowed{}, paths_rejected{};
    std::atomic<std::uint32_t> configure_result{0xffffffffU};
    std::filesystem::path root;
    std::mutex mutex;
    bool attempted{};
};
State& state() { static auto* value = new State; return *value; }
struct PreserveError { DWORD value{GetLastError()}; ~PreserveError() { SetLastError(value); } };
bool read(std::uintptr_t p, void* out, std::size_t n) noexcept { return memory::peek_bytes(p, out, n); }
template<std::size_t N>
bool matches(std::uintptr_t p, const std::array<std::uint8_t, N>& expected) noexcept {
    std::array<std::uint8_t, N> actual{};
    return memory::peek(p, actual) && actual == expected;
}
std::uint32_t __fastcall isolated_storage(std::uintptr_t platform, std::uintptr_t configuration) {
    const auto incoming_error = GetLastError();
    auto& s = state();
    const auto reject = [&](const char* reason) {
        s.path_status.store(reason, std::memory_order_relaxed);
        s.paths_rejected.fetch_add(1, std::memory_order_relaxed);
        try { logging::log(logging::Level::warning, logging::Channel::profile,
            "Offline development profile: native storage configuration rejected: {}", reason); } catch (...) {}
        SetLastError(incoming_error);
        return layout::configure_invalid_path; // handled by native storage
    };
    try {
        const auto base = s.base.load(std::memory_order_acquire);
        const auto path = paths::inspect_storage_path(base, platform, configuration, read);
        if (!path.coherent) return reject(path.status);
        std::array<wchar_t, layout::maximum_path_bytes + 1> wide{};
        const auto wide_length = MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, path.text.data(),
            static_cast<int>(path.length), wide.data(), static_cast<int>(wide.size()));
        if (!wide_length) return reject("invalid_path_encoding");
        const std::filesystem::path supplied(std::wstring(wide.data(), static_cast<std::size_t>(wide_length)));
        if (!supplied.is_absolute()) return reject("relative_path");
        if (!user_data::detail::within(supplied.lexically_normal(), s.root)) return reject("outside_test_root");
        std::error_code error;
        const auto resolved = std::filesystem::weakly_canonical(supplied, error);
        if (error || resolved.empty() || !user_data::detail::within(resolved, s.root)) return reject("outside_test_root");
        const auto again = paths::inspect_storage_path(base, platform, configuration, read);
        if (!again.coherent || again.path_pointer != path.path_pointer || again.length != path.length || again.text != path.text)
            return reject("configuration_changed");
    } catch (...) { return reject("path_validation_failed"); }
    s.path_status.store("isolated", std::memory_order_relaxed);
    s.paths_allowed.fetch_add(1, std::memory_order_relaxed);
    try { logging::write(logging::Level::info, logging::Channel::profile,
        "Offline development profile: native storage path verified inside the development data root."); } catch (...) {}
    SetLastError(incoming_error);
    const auto result = s.configure.load(std::memory_order_acquire)(platform, configuration);
    const auto native_error = GetLastError();
    s.configure_result.store(result, std::memory_order_relaxed);
    try { logging::log(logging::Level::info, logging::Channel::profile,
        "Offline development profile: native local storage configuration returned {}.", result); } catch (...) {}
    SetLastError(native_error);
    return result;
}
bool __fastcall local_gate(std::uintptr_t query) {
    const auto incoming_error = GetLastError();
    const auto caller = reinterpret_cast<std::uintptr_t>(_ReturnAddress());
    auto& s = state();
    const auto original = s.original.load(std::memory_order_acquire);
    s.invocations.fetch_add(1, std::memory_order_relaxed);
    SetLastError(incoming_error);
    const bool native = original(query);
    const auto native_error = GetLastError();
    bool result = native;
    if (native) s.native_allowed.fetch_add(1, std::memory_order_relaxed);
    else if (s.ready.load(std::memory_order_acquire)) {
        const auto base = s.base.load(std::memory_order_acquire);
        bool known_caller{};
        for (const auto returns : adapted_returns) known_caller = known_caller || caller == base + returns;
        if (known_caller) {
            const auto primary = guard::inspect_profile_query(base + layout::settings_manager, read);
            const auto native_query = guard::inspect_native_profile_query(base, primary, read);
            const auto user = guard::inspect_primary_user(base, read);
            const auto again = guard::inspect_profile_query(base + layout::settings_manager, read);
            s.user_status.store(user.status, std::memory_order_relaxed);
            // Never manufacture a user, storage handle, request, or completion.
            // The existing native update performs real local I/O and dispatches
            // its normal success, missing-file, and error callbacks afterwards.
            result = primary.coherent && primary.object == query && native_query.coherent && user.eligible &&
                again.coherent && again.manager == primary.manager && again.begin == primary.begin &&
                again.end == primary.end && again.object == query && again.vtable == primary.vtable &&
                again.function == primary.function;
            (result ? s.adapted : s.rejected).fetch_add(1, std::memory_order_relaxed);
        }
    }
    SetLastError(native_error);
    return result;
}
}

bool initialize_offline_dev_profile(std::uintptr_t base) noexcept {
    PreserveError preserve;
    auto& s = state();
    // Only an isolated offline development launch reaches this point, so say what happened.
    const auto refuse = [&s](const char* status) {
        s.status.store(status);
        logging::log(logging::Level::warning, logging::Channel::profile,
            "Offline development profile unavailable: {}.", status);
        return false;
    };
    try {
        std::lock_guard lock(s.mutex);
        if (s.attempted) return s.ready.load(std::memory_order_acquire) && s.base.load() == base;
        s.attempted = true;
        // --offline sets RESKATE_OFFLINE and --dev-data-root sets RESKATE_DATA_ROOT. Without both,
        // nothing is installed and the game keeps its own answers.
        if (!launcher::offline_mode() || !user_data::development_requested()) return false;
        const auto root = user_data::override_root();
        if (!root) return refuse("requires_isolated_offline_launch");
        if (!supported_build::running_image_matches(base) ||
            !matches(base + layout::storage_gate, layout::storage_gate_prefix) ||
            !matches(base + layout::configure_storage, layout::configure_storage_prefix))
            return refuse("image_or_gate_rejected");
        if (!matches(base + layout::query_update_call, layout::query_update_call_prefix) ||
            !matches(base + layout::list_read_call, layout::list_read_call_prefix))
            return refuse("caller_rejected");
        auto* target = reinterpret_cast<void*>(base + layout::storage_gate);
        auto* storage_target = reinterpret_cast<void*>(base + layout::configure_storage);
        void* relay{};
        if (hook_prepare(target, reinterpret_cast<void*>(&local_gate), &relay) != HookOk || !relay)
            return refuse("prepare_failed");
        void* storage_relay{};
        if (hook_prepare(storage_target, reinterpret_cast<void*>(&isolated_storage), &storage_relay) != HookOk || !storage_relay) {
            (void)hook_remove(target);
            return refuse("storage_prepare_failed");
        }
        s.root = *root;
        s.base.store(base, std::memory_order_release);
        s.original.store(reinterpret_cast<Gate>(relay), std::memory_order_release);
        s.configure.store(reinterpret_cast<Configure>(storage_relay), std::memory_order_release);
        // Publish before enabling: an enabled hook must always have a relay.
        s.ready.store(true, std::memory_order_release);
        if (hook_enable(storage_target) != HookOk || hook_enable(target) != HookOk) {
            s.ready.store(false, std::memory_order_release);
            (void)hook_remove(target);
            (void)hook_remove(storage_target);
            return refuse("enable_failed");
        }
        s.status.store("ready");
        logging::write(logging::Level::info, logging::Channel::profile,
            "Offline development profile: storage hooks ready for this isolated offline launch.");
        return true;
    } catch (...) { return refuse("initialization_failed"); }
}

std::string offline_dev_profile_status() {
    PreserveError preserve;
    const auto& s = state();
    std::ostringstream out;
    out << "Offline development profile: ready=" << s.ready.load() << "; status=" << s.status.load()
        << "; calls=" << s.invocations.load() << "; native_allowed=" << s.native_allowed.load()
        << "; adapted=" << s.adapted.load() << "; rejected=" << s.rejected.load();
    out << "; user=" << s.user_status.load();
    out << "; storage_paths_allowed=" << s.paths_allowed.load() << "; storage_paths_rejected=" << s.paths_rejected.load()
        << "; storage_path=" << s.path_status.load();
    out << "; native_configuration_result=" << s.configure_result.load();
    return out.str();
}
}
