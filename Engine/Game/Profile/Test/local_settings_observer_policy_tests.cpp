#if defined(DINGOSDK_DEV_TOOLS)
#include "Engine/Game/Profile/local_settings_observer_policy.h"
#include "Engine/Game/Profile/local_settings_policy.h"
#include <array>
#include <iostream>
#include <limits>
#include <stdexcept>
#include <thread>
#include <vector>

namespace p = dingosdk::local_settings_observer_policy;
namespace production = dingosdk::local_settings_policy;
namespace {
unsigned checks{}, groups{};
void check(bool value, const char* why) {
    ++checks;
    if (!value) throw std::runtime_error(why);
}
struct Errors {
    std::uint32_t value{};
    auto get() { return [this]() noexcept { return value; }; }
    auto set() { return [this](std::uint32_t next) noexcept { value = next; }; }
};
p::StartupRequest selected_request() {
    return {p::Request::selected, true, true, true, true, true, true};
}
void request_presence_and_installation_facts() {
    ++groups;
    check(p::parse_request(false, L"") == p::Request::absent, "an absent observer request was selected");
    const std::array<std::wstring_view, 8> invalid{
        L"", L"0", L"true", L"01", L"1 ", L" 1", L"11", std::wstring_view(L"1\0", 2)};
    for (const auto value : invalid)
        check(p::parse_request(true, value) == p::Request::invalid, "an inexact observer request was selected");
    check(p::parse_request(true, L"1") == p::Request::selected, "the exact observer opt-in was refused");
    check(p::startup_decision({}) == p::StartupDecision::opt_out, "an absent request inspected installation facts");
    auto request = selected_request();
    check(p::selected(request), "a complete passive observer request was refused");
    request.opt_in = p::Request::invalid;
    check(p::startup_decision(request) == p::StartupDecision::reject, "an invalid request installed the observer");
    for (unsigned missing = 0; missing < 6; ++missing) {
        request = selected_request();
        if (missing == 0) request.ea_offline_active = false;
        if (missing == 1) request.redirect_checked = false;
        if (missing == 2) request.development_root_selected = false;
        if (missing == 3) request.supported_image = false;
        if (missing == 4) request.manager_uncreated = false;
        if (missing == 5) request.production_adapter_absent = false;
        check(!p::selected(request) && p::startup_decision(request) == p::StartupDecision::reject,
            "a missing startup fact or overlapping production adapter admitted observation");
    }
}
void bool_results_and_native_error_are_preserved() {
    ++groups;
    for (const bool native_result : {false, true}) {
        Errors error{31};
        const std::uint32_t captured_entry_error = error.value;
        error.value = 99;
        unsigned originals{}, befores{}, afters{}; bool observation_matches{};
        std::vector<unsigned> order;
        const bool result = p::observe_native(captured_entry_error, [&] {
            ++befores; order.push_back(1); error.value = 101;
        }, [&] {
            ++originals; order.push_back(2);
            check(error.value == captured_entry_error, "native code did not receive the error captured at detour entry");
            error.value = 73; return native_result;
        }, [&](bool observed, std::uint32_t native_error) {
            ++afters; order.push_back(3);
            observation_matches = observed == native_result && native_error == 73 && error.value == 73;
            observed = !observed; native_error = 999; error.value = native_error;
        }, error.get(), error.set());
        check(observation_matches && result == native_result && error.value == 73 &&
                originals == 1 && befores == 1 && afters == 1,
            "passive metadata changed native false/true, call counts or the returned error");
        check(order == std::vector<unsigned>{1, 2, 3}, "observer and original call order changed");
    }
}
void uint32_results_and_raw_arguments_are_preserved() {
    ++groups;
    struct Query { std::uint64_t value; } query{0x123456789abcdef0ULL};
    std::array<std::uint8_t, 4> user{4, 3, 2, 1};
    const std::array<std::uint8_t, 4> original_user = user;
    const char path[]{'a', '\0', 'b', '\0'};
    for (const auto native_result : std::array<std::uint32_t, 4>{0, 1, 0x80000000U, 0xffffffffU}) {
        Errors error{0xfedcba98U};
        unsigned calls{}; bool observation_matches{};
        const auto original = [&](Query* incoming_query, std::uint8_t* incoming_user,
                                  const char* incoming_path, std::uint32_t flags) -> std::uint32_t {
            ++calls;
            check(incoming_query == &query && incoming_user == user.data() && incoming_path == path &&
                    flags == 0xf0e1d2c3U && error.value == 0xfedcba98U,
                "native pointer/scalar arguments or its incoming error changed");
            error.value = 0x87654321U; return native_result;
        };
        const auto result = p::observe_native(error.value, [&] { error.value = 17; },
            [&] { return original(&query, user.data(), path, 0xf0e1d2c3U); },
            [&](std::uint32_t observed, std::uint32_t native_error) {
                observation_matches = observed == native_result && native_error == 0x87654321U;
                error.value = 19;
            }, error.get(), error.set());
        static_assert(std::is_same_v<decltype(result), const std::uint32_t>);
        check(observation_matches && result == native_result && calls == 1 && error.value == 0x87654321U,
            "native configuration return bits, one-call behavior or post-native error changed");
        check(query.value == 0x123456789abcdef0ULL && user == original_user &&
                path[0] == 'a' && path[1] == '\0' && path[2] == 'b',
            "passive composition modified caller-owned query, user or path data");
    }
}
void throwing_observers_cannot_skip_or_change_native() {
    ++groups;
    for (unsigned failures = 0; failures < 4; ++failures) {
        Errors error{41}; unsigned originals{}, afters{}; bool observation_matches{};
        const auto result = p::observe_native(error.value, [&] {
            error.value = 100;
            if (failures & 1U) throw std::runtime_error("before metadata unavailable");
        }, [&]() -> std::uint32_t {
            ++originals; check(error.value == 41, "throwing metadata contaminated native input error");
            error.value = 81; return 0xfedcba98U;
        }, [&](std::uint32_t observed, std::uint32_t native_error) {
            ++afters;
            observation_matches = observed == 0xfedcba98U && native_error == 81;
            error.value = 101;
            if (failures & 2U) throw std::runtime_error("after logging unavailable");
        }, error.get(), error.set());
        check(observation_matches && result == 0xfedcba98U && error.value == 81 && originals == 1 && afters == 1,
            "an observer exception escaped, skipped native code or changed its result/error");
    }
}
void native_exceptions_propagate_with_their_error() {
    ++groups;
    struct NativeFailure { unsigned marker; };
    Errors error{43}; unsigned originals{}, afters{};
    bool propagated{};
    try {
        (void)p::observe_native(error.value, [&] { error.value = 102; throw std::runtime_error("before"); },
            [&]() -> bool {
                ++originals; check(error.value == 43, "native exception fixture lost its incoming error");
                error.value = 91; throw NativeFailure{117};
            }, [&](bool, std::uint32_t) { ++afters; }, error.get(), error.set());
    } catch (const NativeFailure& failure) { propagated = failure.marker == 117; }
    check(propagated && originals == 1 && afters == 0 && error.value == 91,
        "a native exception was swallowed, retried, observed as a return or lost its error");
}
void passive_calls_do_not_change_production_authority() {
    ++groups;
    for (unsigned phase = 0; phase < 3; ++phase) {
        production::Authority authority;
        if (phase == 0) {
            check(authority.begin({L"1", true, true, true, true}) && authority.publish(true),
                "active production fixture was not established");
        }
        if (phase == 1) authority.fail();
        if (phase == 2) authority.revoke();
        const auto before = authority.phase();
        Errors error{47}; unsigned originals{};
        const bool result = p::observe_native(error.value, [&] { error.value = 103; }, [&] {
            ++originals; error.value = 97; return false;
        }, [&](bool, std::uint32_t) { error.value = 104; }, error.get(), error.set());
        check(!result && originals == 1 && error.value == 97 && authority.phase() == before,
            "passive observation adapted native false or changed production authority");
    }
}
void samples_stop_permanently_at_the_cap() {
    ++groups;
    p::SampleBudget zero(0);
    check(zero.acquire() == 0 && zero.used() == 0, "a zero budget emitted a sample");
    p::SampleBudget budget(2);
    check(budget.acquire() == 1 && budget.acquire() == 2 && budget.used() == 2 && budget.limit() == 2,
        "sample ordinals or the initial cap changed");
    for (unsigned attempt = 0; attempt < 1024; ++attempt)
        check(budget.acquire() == 0 && budget.used() == 2, "an exhausted sample budget overflowed or rearmed");
    constexpr auto maximum = (std::numeric_limits<std::uint32_t>::max)();
    static_assert(p::detail::next_sample_count(maximum - 1, maximum) == maximum);
    static_assert(p::detail::next_sample_count(maximum, maximum) == maximum);
    check(p::detail::next_sample_count(maximum, maximum) == maximum,
        "the final representable sample count wrapped around");
    Errors error{53}; p::SampleBudget failing_metadata(1); unsigned samples{}, originals{};
    for (unsigned call = 0; call < 3; ++call) {
        (void)p::observe_native(error.value, [&] {
            if (failing_metadata.acquire()) { ++samples; throw std::runtime_error("metadata unavailable"); }
        }, [&] { ++originals; return false; }, [](bool, std::uint32_t) {}, error.get(), error.set());
    }
    check(samples == 1 && originals == 3 && failing_metadata.used() == 1,
        "a failed observation rearmed its budget or prevented later original calls");
}
void simultaneous_samples_have_unique_bounded_ordinals() {
    ++groups;
    constexpr std::uint32_t cap = 137;
    p::SampleBudget budget(cap);
    std::array<std::atomic<unsigned>, cap + 1> seen{};
    std::atomic<unsigned> out_of_range{};
    const auto collect = [&] {
        for (unsigned attempt = 0; attempt < 256; ++attempt) {
            const auto ordinal = budget.acquire();
            if (ordinal > cap) ++out_of_range;
            else if (ordinal) ++seen[ordinal];
        }
    };
    std::thread first(collect), second(collect);
    first.join(); second.join();
    check(out_of_range.load() == 0 && budget.used() == cap && budget.acquire() == 0,
        "concurrent observation exceeded or revived the sample budget");
    for (std::uint32_t ordinal = 1; ordinal <= cap; ++ordinal)
        check(seen[ordinal].load() == 1, "concurrent observation duplicated or skipped an admitted ordinal");
}
}
int main() {
    try {
        request_presence_and_installation_facts();
        bool_results_and_native_error_are_preserved();
        uint32_results_and_raw_arguments_are_preserved();
        throwing_observers_cannot_skip_or_change_native();
        native_exceptions_propagate_with_their_error();
        passive_calls_do_not_change_production_authority();
        samples_stop_permanently_at_the_cap();
        simultaneous_samples_have_unique_bounded_ordinals();
        std::cout << groups << " local settings observer policy groups, " << checks << " checks\n";
        return 0;
    } catch (const std::exception& error) {
        std::cerr << error.what() << '\n'; return 1;
    }
}
#endif
