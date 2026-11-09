#if defined(DINGOSDK_DEV_TOOLS)
#include "native_settings_observer.h"
#include "native_settings_observer_detours.h"
#include "local_settings_path.h"
#include "offline_boot.h"
#include "user_data_redirect.h"
#include "Engine/Core/Hooks/hooks.h"
#include "Engine/Core/Log/logging.h"
#include "Engine/Core/Platform/launcher_support.h"
#include "Engine/Core/Platform/memory.h"
#include "Engine/Core/Platform/user_data_paths.h"
#include "Engine/Game/Build/addresses.h"
#include "Engine/Game/Build/image_identity.h"
#include "Engine/Game/Build/20260929/local_native_settings.h"
#include "Engine/Game/Profile/local_settings_guard.h"
#include "Engine/Game/Profile/local_settings_policy.h"
#include <Windows.h>
#include <intrin.h>
#include <array>
#include <atomic>
#include <filesystem>
#include <mutex>
#include <string>

namespace dingosdk {
namespace {
namespace pins = addr::local_native_settings;
namespace guard = local_settings_guard;
namespace policy = local_settings_observer_policy;
namespace installation = local_settings_policy;
namespace detail = native_settings_observer_detail;
struct PreserveError {
    DWORD value{GetLastError()};
    ~PreserveError() { SetLastError(value); }
};
std::optional<detail::GateObservation> inspect_gate(std::uintptr_t query, std::uintptr_t caller);
std::optional<detail::StorageObservation> inspect_storage(std::uintptr_t platform, std::uintptr_t configuration);
void note_gate(const detail::GateObservation&, bool, std::uint32_t, std::uint32_t);
void note_storage(const detail::StorageObservation&, std::uint32_t, std::uint32_t, std::uint32_t);
struct State {
    State() {
        detours.inspect_gate = &inspect_gate; detours.inspect_storage = &inspect_storage;
        detours.note_gate = &note_gate; detours.note_storage = &note_storage;
    }
    std::mutex mutex;
    detail::Context detours;
    std::atomic<bool> active{};
    std::atomic<std::uintptr_t> base{};
    std::filesystem::path root;
    policy::SampleBudget unknown_samples{4}, first_samples{16}, second_samples{16}, storage_samples{16};
    bool attempted{}, opted_out{};
};
State& state() { static auto* value = new State; return *value; }
policy::Request request(const wchar_t* name) noexcept {
    std::array<wchar_t, 2> value{};
    SetLastError(ERROR_SUCCESS);
    const auto length = GetEnvironmentVariableW(name, value.data(), static_cast<DWORD>(value.size()));
    const bool present = length || GetLastError() != ERROR_ENVVAR_NOT_FOUND;
    return policy::parse_request(present,
        length == 1 ? std::wstring_view(value.data(), 1) : std::wstring_view{});
}
policy::Request requested() noexcept { return request(L"RESKATE_DEV_LOCAL_SETTINGS_OBSERVE"); }
bool production_absent() noexcept { return request(L"RESKATE_OFFLINE_LOCAL_SETTINGS") == policy::Request::absent; }
bool read(std::uintptr_t address, void* bytes, std::size_t size) noexcept {
    return memory::peek_bytes(address, bytes, size);
}
template<std::size_t Size>
bool matches(std::uintptr_t address, const std::array<std::uint8_t, Size>& expected) noexcept {
    std::array<std::uint8_t, Size> actual{};
    return memory::peek(address, actual) && actual == expected;
}
bool same_path(const std::filesystem::path& a, const std::filesystem::path& b) {
    return user_data::detail::within(a, b) && user_data::detail::within(b, a);
}
bool context_current(const State& s) noexcept {
    try {
        const auto base = s.base.load(std::memory_order_acquire);
        const auto root = user_data::override_root();
        return requested() == policy::Request::selected && production_absent() &&
            offline_boot_active(base) && user_data_redirect_ready() &&
            user_data::development_requested() && root && same_path(*root, s.root) &&
            same_path(redirected_local_app_data().parent_path(), s.root);
    } catch (...) { return false; }
}
detail::Caller known_caller(std::uintptr_t base, std::uintptr_t caller) noexcept {
    if (!installation::approved_caller(base, caller, pins::calls)) return detail::Caller::unknown;
    for (std::size_t index = 0; index < pins::calls.size(); ++index)
        if (caller == base + pins::calls[index].instruction + pins::calls[index].bytes.size())
            return index ? detail::Caller::second : detail::Caller::first;
    return detail::Caller::unknown;
}
std::optional<detail::GateObservation> inspect_gate(std::uintptr_t query, std::uintptr_t caller) {
    auto& s = state();
    if (!s.active.load(std::memory_order_acquire)) return {};
    const auto base = s.base.load(std::memory_order_acquire);
    const auto known = known_caller(base, caller);
    auto& budget = known == detail::Caller::first ? s.first_samples :
        known == detail::Caller::second ? s.second_samples : s.unknown_samples;
    if (!budget.acquire()) return {};
    detail::GateObservation out;
    out.caller = known; out.context_current = context_current(s);
    if (!out.context_current || known == detail::Caller::unknown) return out;
    const auto opening = guard::inspect_profile_query(base, pins::guard_layout, read);
    out.query_coherent = opening.coherent;
    out.primary_query_match = opening.coherent && opening.object && opening.object == query;
    if (!out.primary_query_match) return out;
    const auto typed = guard::inspect_native_profile_query(base, opening, pins::guard_layout, read);
    const auto user = guard::inspect_primary_user(base, pins::guard_layout, read);
    const auto closing = guard::inspect_profile_query(base, pins::guard_layout, read);
    const auto user_again = guard::inspect_primary_user(base, pins::guard_layout, read);
    out.typed_query_coherent = typed.coherent; out.query_storage_present = typed.storage_present;
    out.user_coherent = user.coherent; out.user_present = user.user != 0;
    out.primary_index_zero = user.coherent && user.native_index == 0;
    out.guest = user.coherent && user.guest == 1;
    out.user_provider = user.provider != 0; out.global_provider = user.global_provider != 0;
    out.guest_eligible = user.coherent && user.eligible;
    out.witnesses_agree = guard::observations_qualify(query, opening, typed, user, closing, user_again);
    return out;
}
std::optional<detail::StorageObservation> inspect_storage(std::uintptr_t platform, std::uintptr_t configuration) {
    auto& s = state();
    if (!s.active.load(std::memory_order_acquire) || !s.storage_samples.acquire()) return {};
    detail::StorageObservation out; out.context_current = context_current(s);
    if (!out.context_current) return out;
    const auto base = s.base.load(std::memory_order_acquire);
    const auto path = guard::inspect_storage_path(base, platform, configuration, pins::guard_layout, read);
    out.path_coherent = path.coherent;
    if (!path.coherent) { out.path_verdict = path.status; return out; }
    const auto verdict = local_settings_path::validate(std::string_view(path.text.data(), path.length), s.root);
    out.path_verdict = local_settings_path::status_name(verdict);
    const auto again = guard::inspect_storage_path(base, platform, configuration, pins::guard_layout, read);
    out.path_stable = again.coherent && again.path_pointer == path.path_pointer && again.length == path.length && again.text == path.text;
    if (!out.path_stable) out.path_verdict = "changed";
    return out;
}
void note_gate(const detail::GateObservation& o, bool result, std::uint32_t entry_error, std::uint32_t native_error) {
    const char* caller = o.caller == detail::Caller::first ? "first" : o.caller == detail::Caller::second ? "second" : "unknown";
    logging::log(logging::Level::info, logging::Channel::runtime,
        "Native settings observer: gate caller={} context={} query_coherent={} primary_match={} typed_coherent={} user_coherent={} user_present={} index_zero={} guest={} user_provider={} global_provider={} eligible={} witnesses_agree={} storage_present={} native_result={} entry_error={} native_error={}.",
        caller, o.context_current, o.query_coherent, o.primary_query_match, o.typed_query_coherent,
        o.user_coherent, o.user_present, o.primary_index_zero, o.guest, o.user_provider, o.global_provider,
        o.guest_eligible, o.witnesses_agree, o.query_storage_present, result, entry_error, native_error);
}
void note_storage(const detail::StorageObservation& o, std::uint32_t result, std::uint32_t entry_error, std::uint32_t native_error) {
    logging::log(logging::Level::info, logging::Channel::runtime,
        "Native settings observer: storage context={} path_coherent={} path_stable={} path_verdict={} native_result={} entry_error={} native_error={}.",
        o.context_current, o.path_coherent, o.path_stable, o.path_verdict, result, entry_error, native_error);
}
bool __fastcall observed_gate(std::uintptr_t query) {
    const auto entry_error = static_cast<std::uint32_t>(GetLastError());
    const auto caller = reinterpret_cast<std::uintptr_t>(_ReturnAddress());
    return detail::gate(state().detours, query, caller, entry_error);
}
std::uint32_t __fastcall observed_storage(std::uintptr_t platform, std::uintptr_t configuration) {
    const auto entry_error = static_cast<std::uint32_t>(GetLastError());
    return detail::configure(state().detours, platform, configuration, entry_error);
}
} // namespace

bool start_native_settings_observer(std::uintptr_t base, std::string& error) noexcept {
    PreserveError preserve;
    State* selected_state{};
    const std::array<void*, 2> targets{reinterpret_cast<void*>(base + pins::gate_rva), reinterpret_cast<void*>(base + pins::configure_rva)};
    std::array<bool, 2> owned{};
    const auto remove = [&](unsigned index) noexcept {
        if (!owned[index]) return true;
        try {
            const auto result = hook_remove(targets[index]);
            if (result != HookOk && result != HookNotFound) return false;
            owned[index] = false;
            return true;
        } catch (...) { return false; }
    };
    try {
        auto& s = state(); selected_state = &s;
        std::lock_guard lock(s.mutex);
        const auto selected = requested();
        if (s.attempted) {
            if (s.opted_out && selected == policy::Request::absent) { error.clear(); return true; }
            if (s.active.load(std::memory_order_acquire) && s.base.load(std::memory_order_acquire) == base && context_current(s)) {
                error.clear(); return true;
            }
            error = "Native settings observation cannot be selected or rearmed after its first initialization attempt.";
            return false;
        }
        s.attempted = true;
        if (selected == policy::Request::absent) { s.opted_out = true; error.clear(); return true; }
        const auto fail = [&](const char* message) { s.active.store(false, std::memory_order_release); error = message; return false; };
        if (selected != policy::Request::selected) return fail("RESKATE_DEV_LOCAL_SETTINGS_OBSERVE requires exact 1, or must be absent.");
        const auto root = user_data::override_root();
        const bool image_matches = supported_build::running_image_matches(base);
        if (!image_matches) return fail("Native settings observation refused the unsupported game image.");
        std::uintptr_t manager{};
        const policy::StartupRequest admission{selected, offline_boot_active(base), user_data_redirect_ready(),
            user_data::development_requested() && root.has_value(), image_matches,
            memory::peek(base + pins::profile_settings_manager, manager) && !manager, production_absent()};
        if (!policy::selected(admission)) return fail("Native settings observation requires verified offline EA boot, checked isolated development data, an uncreated settings manager and no production settings request.");
        if (!root || !same_path(redirected_local_app_data().parent_path(), *root)) return fail("Native settings observation data redirect differs from its selected root.");
        if (!matches(base + pins::gate_rva, pins::gate_prefix) || !matches(base + pins::configure_rva, pins::configure_prefix)) return fail("Native settings observation refused unrecognized native function bytes.");
        for (const auto& call : pins::calls)
            if (!matches(base + call.instruction, call.bytes)) return fail("Native settings observation refused unrecognized native caller bytes.");
        s.root = *root; s.base.store(base, std::memory_order_release);
        const std::array<void*, 2> replacements{reinterpret_cast<void*>(&observed_gate), reinterpret_cast<void*>(&observed_storage)};
        installation::InstallResult installed;
        {
            HookBatch batch;
            installed = installation::install_pair(
                [&](unsigned index) {
                    void* relay{};
                    const bool prepared = hook_prepare(targets[index], replacements[index], &relay) == HookOk;
                    owned[index] = prepared;
                    if (prepared && relay) {
                        if (!index) s.detours.original_gate.store(reinterpret_cast<detail::Gate>(relay), std::memory_order_release);
                        else s.detours.original_configure.store(reinterpret_cast<detail::Configure>(relay), std::memory_order_release);
                    }
                    return installation::PrepareResult{prepared, prepared && relay != nullptr};
                }, [&](unsigned index) { return hook_enable(targets[index]) == HookOk; },
                [] { return hook_apply_queued() == HookOk; }, remove);
        }
        if (!installed.verified()) return fail(installed.cleanup_complete ? "Native settings observation hook transaction failed and was rolled back." : "Native settings observation rollback failed; the game must not resume.");
        if (!context_current(s) || !memory::peek(base + pins::profile_settings_manager, manager) || manager) {
            const bool storage_removed = remove(1); const bool gate_removed = remove(0);
            return fail(storage_removed && gate_removed ? "Native settings observation prerequisites changed before publication." : "Native settings observation prerequisites changed and rollback failed; the game must not resume.");
        }
        s.active.store(true, std::memory_order_release);
        error.clear();
        logging::log(logging::Level::info, logging::Channel::runtime,
            "Native settings observer: passive hooks installed; steam_offline={}; maximum gate samples=36, storage samples=16. Native results and errors are unchanged.", launcher::offline_mode());
        return true;
    } catch (...) {
        if (selected_state) selected_state->active.store(false, std::memory_order_release);
        const bool storage_removed = remove(1); const bool gate_removed = remove(0);
        try {
            error = storage_removed && gate_removed ? "Native settings observation initialization failed; the game must not resume." :
                "Native settings observation initialization and rollback failed; the game must not resume.";
        } catch (...) { error.clear(); }
        return false;
    }
}
} // namespace dingosdk
#endif
