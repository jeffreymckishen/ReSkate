#if defined(DINGOSDK_DEV_TOOLS)
#include "Extension/Boot/native_settings_observer_detours.h"
#include <array>
#include <cstdio>
#include <limits>
#include <stdexcept>
#include <string>

namespace d = dingosdk::native_settings_observer_detail;
namespace {
unsigned groups{}, checks{};
void check(bool value, const char* message) {
    ++checks;
    if (!value) throw std::runtime_error(message);
}
struct Fixture {
    unsigned originals{}, observations{}, notes{};
    std::uintptr_t query{}, caller{}, platform{}, configuration{};
    DWORD entry_error{31}, native_error{73};
    bool native_bool{}, throw_before{}, throw_after{}, throw_native{}, no_metadata{};
    std::uint32_t native_storage{};
    bool original_arguments{}, original_error{}, noted_result{}, noted_errors{};
};
Fixture* current{};
struct NativeFailure {};
bool __fastcall original_gate(std::uintptr_t query) {
    auto& f = *current; ++f.originals;
    f.original_arguments = query == f.query; f.original_error = GetLastError() == f.entry_error;
    SetLastError(f.native_error);
    if (f.throw_native) throw NativeFailure{};
    return f.native_bool;
}
std::uint32_t __fastcall original_configure(std::uintptr_t platform, std::uintptr_t configuration) {
    auto& f = *current; ++f.originals;
    f.original_arguments = platform == f.platform && configuration == f.configuration;
    f.original_error = GetLastError() == f.entry_error;
    SetLastError(f.native_error);
    if (f.throw_native) throw NativeFailure{};
    return f.native_storage;
}
std::optional<d::GateObservation> inspect_gate(std::uintptr_t query, std::uintptr_t caller) {
    auto& f = *current; ++f.observations;
    check(query == f.query && caller == f.caller, "gate metadata arguments changed");
    SetLastError(101);
    if (f.throw_before) throw std::runtime_error("unavailable metadata");
    if (f.no_metadata) return {};
    d::GateObservation out; out.primary_query_match = true; out.guest_eligible = true;
    return out;
}
std::optional<d::StorageObservation> inspect_storage(std::uintptr_t platform, std::uintptr_t configuration) {
    auto& f = *current; ++f.observations;
    check(platform == f.platform && configuration == f.configuration, "storage metadata arguments changed");
    SetLastError(102);
    if (f.throw_before) throw std::runtime_error("unavailable path");
    if (f.no_metadata) return {};
    d::StorageObservation out; out.path_coherent = true; out.path_verdict = "outside_selected_root";
    return out;
}
void note_gate(const d::GateObservation&, bool result, std::uint32_t entry, std::uint32_t native) {
    auto& f = *current; ++f.notes;
    f.noted_result = result == f.native_bool;
    f.noted_errors = entry == f.entry_error && native == f.native_error && GetLastError() == f.native_error;
    SetLastError(103);
    if (f.throw_after) throw std::runtime_error("log unavailable");
}
void note_storage(const d::StorageObservation&, std::uint32_t result, std::uint32_t entry, std::uint32_t native) {
    auto& f = *current; ++f.notes;
    f.noted_result = result == f.native_storage;
    f.noted_errors = entry == f.entry_error && native == f.native_error && GetLastError() == f.native_error;
    SetLastError(104);
    if (f.throw_after) throw std::runtime_error("log unavailable");
}
void prepare(d::Context& context, Fixture& fixture) {
    current = &fixture;
    context.original_gate.store(&original_gate, std::memory_order_release);
    context.original_configure.store(&original_configure, std::memory_order_release);
    context.inspect_gate = &inspect_gate; context.inspect_storage = &inspect_storage;
    context.note_gate = &note_gate; context.note_storage = &note_storage;
}
void gate_false_and_true_are_exact_with_eligible_metadata() {
    ++groups;
    std::array<std::uint32_t, 4> query{1, 2, 3, 4}; const auto before = query;
    for (const bool result : {false, true}) {
        Fixture f; f.native_bool = result; f.query = reinterpret_cast<std::uintptr_t>(query.data()); f.caller = 117;
        d::Context context; prepare(context, f);
        SetLastError(999); // State bookkeeping happened after the real detour captured entry_error.
        const auto actual = d::gate(context, f.query, f.caller, f.entry_error);
        check(actual == result && f.originals == 1 && f.original_arguments && f.original_error,
            "actual gate composition changed false/true, raw RCX, incoming error or call count");
        check(f.notes == 1 && f.noted_result && f.noted_errors && GetLastError() == f.native_error,
            "gate logging changed the native result/error or recorded a different result");
        check(query == before, "gate composition wrote caller-owned query bytes");
    }
}
void rejected_path_metadata_never_refuses_native_storage() {
    ++groups;
    std::array<std::uint32_t, 4> platform{5, 6, 7, 8}, configuration{9, 10, 11, 12};
    const auto before_platform = platform, before_configuration = configuration;
    for (const auto result : {0U, 11U, 0x80000000U, (std::numeric_limits<std::uint32_t>::max)()}) {
        Fixture f; f.native_storage = result; f.platform = reinterpret_cast<std::uintptr_t>(platform.data());
        f.configuration = reinterpret_cast<std::uintptr_t>(configuration.data());
        d::Context context; prepare(context, f); SetLastError(999);
        const auto actual = d::configure(context, f.platform, f.configuration, f.entry_error);
        check(actual == result && f.originals == 1 && f.original_arguments && f.original_error,
            "actual storage composition refused native, changed pointer arguments or lost result bits");
        check(f.notes == 1 && f.noted_result && f.noted_errors && GetLastError() == f.native_error,
            "storage observation changed native result/error");
        check(platform == before_platform && configuration == before_configuration, "observer changed native storage inputs");
    }
}
void observer_failures_cannot_skip_or_retry_native() {
    ++groups;
    for (unsigned failure = 0; failure < 4; ++failure) {
        for (const bool storage : {false, true}) {
            Fixture f; f.query = 19; f.caller = 23; f.platform = 29; f.configuration = 31;
            f.native_storage = 0xfedcba98U; f.throw_before = (failure & 1U) != 0; f.throw_after = (failure & 2U) != 0;
            d::Context context; prepare(context, f); SetLastError(999);
            const auto actual = storage ? d::configure(context, f.platform, f.configuration, f.entry_error) :
                static_cast<std::uint32_t>(d::gate(context, f.query, f.caller, f.entry_error));
            check(actual == (storage ? f.native_storage : 0U) && f.originals == 1 && f.original_arguments && f.original_error && GetLastError() == f.native_error,
                "throwing metadata/logging skipped or retried native, changed its false/result or last error");
            check(f.notes == (f.throw_before ? 0U : 1U), "a failed metadata sample invented a log record");
            if (!f.throw_before) check(f.noted_result && f.noted_errors, "throwing sink did not receive native observations");
        }
    }
}
void no_metadata_and_inactive_callbacks_still_forward() {
    ++groups;
    for (const bool null_callbacks : {false, true}) {
        Fixture f; f.query = 37; f.platform = 41; f.configuration = 43; f.no_metadata = true;
        d::Context context; prepare(context, f);
        if (null_callbacks) { context.inspect_gate = nullptr; context.inspect_storage = nullptr; context.note_gate = nullptr; context.note_storage = nullptr; }
        SetLastError(999); check(!d::gate(context, f.query, f.caller, f.entry_error), "inactive observer changed native false");
        check(f.originals == 1 && f.notes == 0 && f.original_error && GetLastError() == f.native_error, "inactive gate did not preserve native call/error");
        f.originals = 0; SetLastError(999);
        check(d::configure(context, f.platform, f.configuration, f.entry_error) == f.native_storage && f.originals == 1 && f.notes == 0 && f.original_error && GetLastError() == f.native_error,
            "inactive storage observer did not forward exactly once");
    }
}
void zero_and_full_width_errors_are_not_replaced_by_observer_errors() {
    ++groups;
    for (const DWORD entry : {DWORD{0}, (std::numeric_limits<DWORD>::max)()}) {
        for (const DWORD native : {DWORD{0}, (std::numeric_limits<DWORD>::max)()}) {
            Fixture f; f.entry_error = entry; f.native_error = native;
            d::Context context; prepare(context, f); SetLastError(999);
            check(!d::gate(context, f.query, f.caller, entry) && f.originals == 1 && f.original_error && GetLastError() == native,
                "zero/full-width native gate error was replaced by observation bookkeeping");
            f.originals = 0; SetLastError(999);
            check(d::configure(context, f.platform, f.configuration, entry) == 0 && f.originals == 1 && f.original_error && GetLastError() == native,
                "zero/full-width native storage error was replaced by observation bookkeeping");
        }
    }
}
void native_exceptions_are_not_converted_into_returns() {
    ++groups;
    for (const bool storage : {false, true}) {
        Fixture f; f.query = 47; f.platform = 53; f.configuration = 59; f.throw_native = true;
        d::Context context; prepare(context, f); bool propagated{}; SetLastError(999);
        try {
            if (storage) (void)d::configure(context, f.platform, f.configuration, f.entry_error);
            else (void)d::gate(context, f.query, f.caller, f.entry_error);
        } catch (const NativeFailure&) { propagated = true; }
        check(propagated && f.originals == 1 && f.original_error && f.notes == 0 && GetLastError() == f.native_error,
            "native exception was swallowed, retried, recorded as a return or lost its error");
    }
}
}
int main() {
    try {
        gate_false_and_true_are_exact_with_eligible_metadata();
        rejected_path_metadata_never_refuses_native_storage();
        observer_failures_cannot_skip_or_retry_native();
        no_metadata_and_inactive_callbacks_still_forward();
        zero_and_full_width_errors_are_not_replaced_by_observer_errors();
        native_exceptions_are_not_converted_into_returns();
        std::printf("native settings observer detours: %u groups, %u checks\n", groups, checks);
        return 0;
    } catch (const std::exception& error) { std::fprintf(stderr, "%s\n", error.what()); return 1; }
}
#endif
