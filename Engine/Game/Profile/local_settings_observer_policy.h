#pragma once

#if defined(DINGOSDK_DEV_TOOLS)
#include <atomic>
#include <cstdint>
#include <functional>
#include <string_view>
#include <type_traits>

namespace dingosdk::local_settings_observer_policy {

enum class Request : std::uint8_t { absent, selected, invalid };
constexpr Request parse_request(bool present, std::wstring_view value) noexcept {
    if (!present) return Request::absent;
    return value == L"1" ? Request::selected : Request::invalid;
}

struct StartupRequest {
    Request opt_in{Request::absent};
    // Passive observation needs the guarded local route, regardless of Steam mode.
    bool ea_offline_active{}, redirect_checked{}, development_root_selected{};
    bool supported_image{}, manager_uncreated{}, production_adapter_absent{};
};
enum class StartupDecision : std::uint8_t { opt_out, install, reject };
constexpr StartupDecision startup_decision(const StartupRequest& request) noexcept {
    if (request.opt_in == Request::absent) return StartupDecision::opt_out;
    if (request.opt_in != Request::selected) return StartupDecision::reject;
    return request.ea_offline_active && request.redirect_checked && request.development_root_selected &&
        request.supported_image && request.manager_uncreated && request.production_adapter_absent
        ? StartupDecision::install : StartupDecision::reject;
}
constexpr bool selected(const StartupRequest& request) noexcept {
    return startup_decision(request) == StartupDecision::install;
}

namespace detail {
template<class SetError> struct RestoreError {
    SetError& set_error;
    std::uint32_t error;
    ~RestoreError() noexcept { std::invoke(set_error, error); }
};
constexpr std::uint32_t next_sample_count(std::uint32_t count, std::uint32_t limit) noexcept {
    return count < limit ? count + 1 : count;
}
}

// Capture entry_error in the detour before accessing its state. Observation must
// not change the error seen by native code or the result and error it returns.
template<class Before, class Native, class After, class GetError, class SetError>
auto observe_native(std::uint32_t entry_error, Before&& before, Native&& native, After&& after,
    GetError&& get_error, SetError&& set_error) -> std::invoke_result_t<Native&> {
    using Result = std::invoke_result_t<Native&>;
    static_assert(std::is_same_v<Result, bool> || std::is_same_v<Result, std::uint32_t>);
    static_assert(std::is_nothrow_invocable_r_v<std::uint32_t, GetError&>);
    static_assert(std::is_nothrow_invocable_v<SetError&, std::uint32_t>);
    detail::RestoreError<SetError> restore{set_error, entry_error};
    try { std::invoke(before); } catch (...) {}
    std::invoke(set_error, entry_error);
    const Result result = [&]() -> Result {
        try { return std::invoke(native); }
        catch (...) {
            restore.error = static_cast<std::uint32_t>(std::invoke(get_error));
            throw;
        }
    }();
    const auto native_error = static_cast<std::uint32_t>(std::invoke(get_error));
    restore.error = native_error;
    try { std::invoke(after, result, native_error); } catch (...) {}
    return result;
}

// Attempts consume the budget even when metadata collection fails. There is no
// reset, and a capped counter never increments again or wraps into a new sample.
class SampleBudget {
public:
    explicit SampleBudget(std::uint32_t limit) noexcept : limit_(limit) {}
    std::uint32_t acquire() noexcept {
        auto observed = used_.load(std::memory_order_relaxed);
        while (observed < limit_) {
            const auto next = detail::next_sample_count(observed, limit_);
            if (used_.compare_exchange_weak(observed, next, std::memory_order_relaxed,
                    std::memory_order_relaxed)) return next;
        }
        return 0;
    }
    std::uint32_t used() const noexcept { return used_.load(std::memory_order_relaxed); }
    std::uint32_t limit() const noexcept { return limit_; }
private:
    const std::uint32_t limit_;
    std::atomic<std::uint32_t> used_{};
};

} // namespace dingosdk::local_settings_observer_policy
#endif
