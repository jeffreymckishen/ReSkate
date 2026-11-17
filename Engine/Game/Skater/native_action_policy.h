#pragma once
#include "native_action.h"
#include <cstdint>

namespace dingosdk::skater_action {
inline constexpr std::uint64_t offer_timeout_ms = 250;

struct State {
    bool known{}, ragdoll_known{}, ragdoll{}, in_air_known{}, in_air{};
    std::uint32_t value{};
    bool operator==(const State&) const = default;
};

constexpr Reason lifetime_fence(std::uint64_t expected_lifetime, std::uint64_t current_lifetime,
                                std::uint64_t expected_world, std::uint64_t current_world) noexcept {
    if (expected_lifetime != current_lifetime) return Reason::native_lifetime_changed;
    return expected_world == current_world ? Reason::none : Reason::world_changed;
}
} // namespace dingosdk::skater_action
